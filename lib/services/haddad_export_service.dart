import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/haddad_data.dart';
import '../data/majlisunnoor_data.dart';
import '../widgets/ornate_marker_widgets.dart';
import 'export_service.dart';

/// High-DPI 9:16 mobile portrait PDF booklet generator for Ratib al-Haddad
/// rendered via Flutter's Skia text shaper with amber-gold manuscript borders,
/// custom vector ayah rosettes, uniform Dua pause medallions, crimson repeat
/// counts, inline Mu'awwidhat Surahs, and 2-column closing Baiths.
class HaddadExportService {
  HaddadExportService._();

  static const double _pageW = 396.0;
  static const double _pageH = 704.0; // Exact 9:16 mobile portrait aspect ratio
  static const double _pixelRatio = 3.0; // 1188 x 2112 px crisp mobile pages

  static const Rect _outerRect = Rect.fromLTWH(10, 12, _pageW - 20, _pageH - 28);
  static const Rect _contentRect = Rect.fromLTWH(22, 34, _pageW - 44, _pageH - 68);

  static const Color _borderGold = Color(0xFFD97706);
  static const Color _headingMaroon = Color(0xFF7F1D1D);
  static const Color _crimsonRed = Color(0xFFB91C1C);
  static const Color _purpleRubric = Color(0xFF7E22CE);
  static const Color _basmalahBlue = Color(0xFF1D4ED8);
  static const Color _inkBlack = Color(0xFF111827);
  static const Color _dividerGray = Color(0xFFCBD5E1);

  static Future<Uint8List> buildHaddadPdf({
    String arabicFontFamily = 'UthmanicHafs',
  }) async {
    final builder = _HaddadMobileBuilder(
      innerWidth: _contentRect.width,
      maxHeight: _contentRect.height,
    );

    try {
      // 1. Header Calligraphy & Subtitle
      builder.addCentered(
        HaddadCatalog.bookletTitleArabic,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 31,
          fontWeight: FontWeight.w700,
          color: _headingMaroon,
          height: 1.30,
        ),
        gapAfter: 2,
      );
      builder.addCentered(
        HaddadCatalog.bookletSubtitleArabic,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 16.5,
          fontWeight: FontWeight.w700,
          color: _headingMaroon,
          height: 1.30,
        ),
        gapAfter: 6,
      );
      builder.addCentered(
        HaddadCatalog.basmalah,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: _inkBlack,
          height: 1.45,
        ),
        gapAfter: 8,
        reserveBelow: 72,
      );

      // 2. Opening Quran Passages (with custom vector gold ayah rosettes)
      final quranStyle = TextStyle(
        fontFamily: arabicFontFamily,
        fontSize: 20.4,
        height: 1.90,
        color: _inkBlack,
      );

      for (final q in HaddadCatalog.openingQuranPassages) {
        if (q.leadDedication != null && q.leadDedication!.isNotEmpty) {
          builder.addRichParagraph(
            [
              TextSpan(
                text: '${q.leadDedication!} ',
                style: const TextStyle(
                  fontFamily: 'Amiri',
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: _inkBlack,
                  height: 1.55,
                ),
              ),
              if (q.leadHighlightWord != null)
                TextSpan(
                  text: q.leadHighlightWord!,
                  style: const TextStyle(
                    fontFamily: 'Amiri',
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: _crimsonRed,
                    height: 1.55,
                  ),
                ),
            ],
            align: TextAlign.center,
            gapAfter: 6,
            reserveBelow: 84,
          );
        }
        if (q.basmalah != null && q.basmalah!.isNotEmpty) {
          builder.addCentered(
            q.basmalah!,
            const TextStyle(
              fontFamily: 'Amiri',
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: _basmalahBlue,
              height: 1.42,
            ),
            gapAfter: 4,
            reserveBelow: 80,
          );
        }

        final para = MeasuredPdfParagraph.fromAyahs(
          ayahs: q.ayahs,
          verseStyle: quranStyle,
          maxWidth: _contentRect.width,
          badgeSize: 19.2,
          ringColor: _borderGold,
          textColor: _headingMaroon,
        );
        builder.addMeasuredParagraph(para, gapAfter: 8);
      }

      builder.addSpacer(4);

      // 3. 18 Sequential Dhikrs with crimson repeat counts
      const dhikrStyle = TextStyle(
        fontFamily: 'Amiri',
        fontSize: 20.0,
        fontWeight: FontWeight.w600,
        height: 1.88,
        color: _inkBlack,
      );
      const countStyle = TextStyle(
        fontFamily: 'Amiri',
        fontSize: 18.2,
        fontWeight: FontWeight.w700,
        height: 1.88,
        color: _crimsonRed,
      );

      final List<InlineSpan> dhikrFlowSpans = [];
      for (int i = 0; i < HaddadCatalog.dhikrs.length; i++) {
        final d = HaddadCatalog.dhikrs[i];
        dhikrFlowSpans.add(TextSpan(text: d.arabicText, style: dhikrStyle));
        dhikrFlowSpans.add(
          TextSpan(
            text: ' (${HaddadCatalog.toArabicDigits(d.repeatCount)}) ',
            style: countStyle,
          ),
        );
        if (i % 3 == 2 && i < HaddadCatalog.dhikrs.length - 1) {
          builder.addRichParagraph(
            List<InlineSpan>.from(dhikrFlowSpans),
            gapAfter: 6,
          );
          dhikrFlowSpans.clear();
        }
      }
      if (dhikrFlowSpans.isNotEmpty) {
        builder.addRichParagraph(dhikrFlowSpans, gapAfter: 8);
      }

      // 4. Tahlil & Ahlul-Bayt Blessing (uniform gold Dua medallion)
      builder.addMeasuredParagraph(
        MeasuredPdfParagraph.fromDuaMarkerText(
          text: HaddadCatalog.tahlilAndAhlulBaytBlessing,
          bodyStyle: dhikrStyle,
          maxWidth: _contentRect.width,
          badgeSize: 18.5,
          ringColor: _borderGold,
        ),
        gapAfter: 10,
      );

      // 5. Mu'awwidhat Rubric + Ikhlas (3x), Falaq, Nas (vector crimson rosettes)
      builder.addCentered(
        HaddadCatalog.muawwidhatRubricArabic,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 18.0,
          fontWeight: FontWeight.w700,
          color: _purpleRubric,
          height: 1.5,
        ),
        gapAfter: 6,
        reserveBelow: 90,
      );

      for (final surah in [
        MajlisunnoorCatalog.closingIkhlas,
        MajlisunnoorCatalog.closingFalaq,
        MajlisunnoorCatalog.closingNas,
      ]) {
        if (surah.basmalah != null && surah.basmalah!.isNotEmpty) {
          builder.addCentered(
            surah.basmalah!,
            const TextStyle(
              fontFamily: 'Amiri',
              fontSize: 17.5,
              fontWeight: FontWeight.w700,
              color: _basmalahBlue,
              height: 1.42,
            ),
            gapAfter: 3,
            reserveBelow: 72,
          );
        }
        final surahPara = MeasuredPdfParagraph.fromAyahs(
          ayahs: surah.ayahs,
          verseStyle: quranStyle.copyWith(fontSize: 19.6),
          maxWidth: _contentRect.width,
          badgeSize: 18.6,
          ringColor: _crimsonRed,
          textColor: _crimsonRed,
          repeatLabelArabic: surah.repeatCount > 1
              ? HaddadCatalog.toArabicDigits(surah.repeatCount)
              : null,
          repeatLabelStyle: countStyle.copyWith(fontSize: 17.5),
        );
        builder.addMeasuredParagraph(surahPara, gapAfter: 7);
      }

      builder.addSpacer(4);

      // 6. Dedications & Fatiha Prompts
      for (final ded in HaddadCatalog.dedications) {
        builder.addRichParagraph(
          [
            TextSpan(text: '${ded.text} ', style: dhikrStyle),
            TextSpan(text: ded.promptArabic, style: countStyle),
          ],
          gapAfter: 8,
        );
      }

      // 7. Closing Dua (dynamically paginated by pause clauses so no page overflows)
      builder.addCentered(
        HaddadCatalog.closingDuaTitleArabic,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 25,
          fontWeight: FontWeight.w700,
          color: _crimsonRed,
          height: 1.35,
        ),
        gapAfter: 6,
        reserveBelow: 90,
      );

      _addPaginatedDuaClauses(
        builder,
        HaddadCatalog.closingDuaBodyArabic,
        bodyStyle: dhikrStyle,
        badgeSize: 18.5,
        ringColor: _borderGold,
      );

      final refrainSpans = <InlineSpan>[];
      for (int i = 0; i < HaddadCatalog.closingDuaRefrains.length; i++) {
        final r = HaddadCatalog.closingDuaRefrains[i];
        if (i > 0) refrainSpans.add(TextSpan(text: '  ', style: dhikrStyle));
        refrainSpans.add(TextSpan(text: r.arabicText, style: dhikrStyle));
        refrainSpans.add(
          TextSpan(
            text: ' (${HaddadCatalog.toArabicDigits(r.repeatCount)})',
            style: countStyle,
          ),
        );
      }
      builder.addRichParagraph(
        refrainSpans,
        align: TextAlign.center,
        gapAfter: 12,
      );

      // 8. Closing 2-Column Baith Couplets (3x)
      final double colW = (_contentRect.width - 14) / 2;
      final double rightColLeft = _contentRect.right - colW;
      final double leftColLeft = _contentRect.left;
      final double centerX = _contentRect.left + _contentRect.width / 2;

      const baithStyle = TextStyle(
        fontFamily: 'Amiri',
        fontSize: 15.0,
        fontWeight: FontWeight.w700,
        height: 1.60,
        color: _inkBlack,
      );

      final List<({TextPainter right, TextPainter left, double h})>
          measuredBaiths = [];
      double totalBaithBlockH = 14;
      for (final b in HaddadCatalog.closingBaiths) {
        final rTp = TextPainter(
          text: TextSpan(text: b.right, style: baithStyle),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        )..layout(maxWidth: colW);
        final lTp = TextPainter(
          text: TextSpan(
            children: [
              TextSpan(text: '${b.left} ', style: baithStyle),
              TextSpan(
                text: '(${HaddadCatalog.toArabicDigits(b.repeatCount)})',
                style: countStyle.copyWith(fontSize: 14.0),
              ),
            ],
          ),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        )..layout(maxWidth: colW);
        builder.addDisposer(rTp.dispose);
        builder.addDisposer(lTp.dispose);

        final rowH = (rTp.height > lTp.height ? rTp.height : lTp.height) + 6;
        measuredBaiths.add((right: rTp, left: lTp, h: rowH));
        totalBaithBlockH += rowH;
      }

      builder.addRawOp(totalBaithBlockH + 8, (canvas, y) {
        double curY = y;
        canvas.drawLine(
          Offset(_contentRect.left, curY),
          Offset(_contentRect.right, curY),
          Paint()
            ..color = _inkBlack.withValues(alpha: 0.55)
            ..strokeWidth = 0.8,
        );
        canvas.drawLine(
          Offset(_contentRect.left, curY + 2.5),
          Offset(_contentRect.right, curY + 2.5),
          Paint()
            ..color = _inkBlack.withValues(alpha: 0.55)
            ..strokeWidth = 0.8,
        );
        curY += 6;
        final double blockTop = curY;

        for (final row in measuredBaiths) {
          row.right.paint(
            canvas,
            Offset(rightColLeft + (colW - row.right.width) / 2, curY),
          );
          row.left.paint(
            canvas,
            Offset(leftColLeft + (colW - row.left.width) / 2, curY),
          );
          curY += row.h;
        }

        canvas.drawLine(
          Offset(centerX, blockTop),
          Offset(centerX, curY - 3),
          Paint()
            ..color = _dividerGray
            ..strokeWidth = 0.8,
        );

        canvas.drawLine(
          Offset(_contentRect.left, curY),
          Offset(_contentRect.right, curY),
          Paint()
            ..color = _inkBlack.withValues(alpha: 0.55)
            ..strokeWidth = 0.8,
        );
        canvas.drawLine(
          Offset(_contentRect.left, curY + 2.5),
          Offset(_contentRect.right, curY + 2.5),
          Paint()
            ..color = _inkBlack.withValues(alpha: 0.55)
            ..strokeWidth = 0.8,
        );
      });

      // 9. Final Salawat (10x)
      builder.addCentered(
        '${HaddadCatalog.finalSalawat.arabicText} (${HaddadCatalog.toArabicDigits(HaddadCatalog.finalSalawat.repeatCount)})',
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 19.5,
          fontWeight: FontWeight.w700,
          color: _inkBlack,
          height: 1.5,
        ),
        gapAfter: 4,
      );

      final pagePngs = <Uint8List>[];
      final pageSizes = <Size>[];
      for (int p = 0; p < builder.pages.length; p++) {
        final ops = builder.pages[p];
        final png = await _renderBookletPage(
          pageNumber: p + 1,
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
    String arabicFontFamily = 'UthmanicHafs',
  }) async {
    final bytes = await buildHaddadPdf(arabicFontFamily: arabicFontFamily);
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: 'Ratib_Al_Haddad_Ibadia',
    );
  }

  static Future<bool> sharePdf({
    String arabicFontFamily = 'UthmanicHafs',
    required String title,
  }) async {
    final bytes = await buildHaddadPdf(arabicFontFamily: arabicFontFamily);
    return ExportService.sharePdfBytes(
      bytes: bytes,
      baseName: 'Ratib_Al_Haddad_Ibadia',
      title: title,
    );
  }

  static void _addPaginatedDuaClauses(
    _HaddadMobileBuilder builder,
    String text, {
    required TextStyle bodyStyle,
    required double badgeSize,
    required Color ringColor,
  }) {
    final rawClauses = text
        .split(' ۝ ')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .map((c) => c.endsWith('۝') ? c : '$c ۝')
        .toList(growable: false);

    int start = 0;
    while (start < rawClauses.length) {
      if (builder.hasContentOnCurrentPage && builder.remaining < 84) {
        builder.startNewPage();
      }
      final double budget = builder.remaining;
      int lo = start + 1;
      int hi = rawClauses.length;

      final firstAttempt = MeasuredPdfParagraph.fromDuaMarkerText(
        text: rawClauses[start],
        bodyStyle: bodyStyle,
        maxWidth: _contentRect.width,
        badgeSize: badgeSize,
        ringColor: ringColor,
      );
      if (firstAttempt.height > budget && builder.hasContentOnCurrentPage) {
        firstAttempt.dispose();
        builder.startNewPage();
        continue;
      }

      MeasuredPdfParagraph? chosen = firstAttempt;
      int chosenEnd = lo;

      if (lo < hi) {
        final fullAttempt = MeasuredPdfParagraph.fromDuaMarkerText(
          text: rawClauses.sublist(start, hi).join(' '),
          bodyStyle: bodyStyle,
          maxWidth: _contentRect.width,
          badgeSize: badgeSize,
          ringColor: ringColor,
        );
        if (fullAttempt.height <= budget) {
          chosen.dispose();
          chosen = fullAttempt;
          chosenEnd = hi;
        } else {
          fullAttempt.dispose();
          int left = lo + 1;
          int right = hi - 1;
          while (left <= right) {
            final mid = (left + right) >> 1;
            final candidate = MeasuredPdfParagraph.fromDuaMarkerText(
              text: rawClauses.sublist(start, mid).join(' '),
              bodyStyle: bodyStyle,
              maxWidth: _contentRect.width,
              badgeSize: badgeSize,
              ringColor: ringColor,
            );
            if (candidate.height <= budget) {
              chosen?.dispose();
              chosen = candidate;
              chosenEnd = mid;
              left = mid + 1;
            } else {
              candidate.dispose();
              right = mid - 1;
            }
          }
        }
      }

      builder.addMeasuredParagraph(chosen!, gapAfter: 8);
      start = chosenEnd;
      if (start < rawClauses.length) {
        builder.startNewPage();
      }
    }
  }

  static Future<Uint8List> _renderBookletPage({
    required int pageNumber,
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

    final pageLabel = HaddadCatalog.toArabicDigits(pageNumber);
    final numTp = TextPainter(
      text: TextSpan(
        text: pageLabel,
        style: const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: _inkBlack,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    final pillW = (numTp.width + 18).clamp(28.0, 64.0);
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

    final footerTp = TextPainter(
      text: const TextSpan(
        text: 'Ibadia • رَاتِبُ الْحَدَّادْ',
        style: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: _headingMaroon,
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
        throw Exception('Failed to encode Ratib al-Haddad page PNG');
      }
      return bd.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }
}

class _HaddadPdfOp {
  final double height;
  final void Function(Canvas canvas, double y) paint;

  const _HaddadPdfOp({required this.height, required this.paint});
}

class _HaddadMobileBuilder {
  final double innerWidth;
  final double maxHeight;
  final List<List<_HaddadPdfOp>> pages = [[]];
  final List<VoidCallback> _disposers = [];
  double _usedH = 0;

  _HaddadMobileBuilder({
    required this.innerWidth,
    required this.maxHeight,
  });

  bool get hasContentOnCurrentPage => pages.last.isNotEmpty;
  double get remaining => (maxHeight - _usedH).clamp(0.0, maxHeight);

  void addDisposer(VoidCallback fn) => _disposers.add(fn);

  void startNewPage() {
    if (pages.last.isNotEmpty) {
      pages.add([]);
      _usedH = 0;
    }
  }

  void addSpacer(double h) {
    if (!hasContentOnCurrentPage) return;
    if (_usedH + h > maxHeight) {
      startNewPage();
      return;
    }
    pages.last.add(_HaddadPdfOp(height: h, paint: (_, __) {}));
    _usedH += h;
  }

  void addRawOp(double h, void Function(Canvas, double) paint) {
    if (hasContentOnCurrentPage && _usedH + h > maxHeight) {
      startNewPage();
    }
    pages.last.add(_HaddadPdfOp(height: h, paint: paint));
    _usedH += h;
  }

  void addCentered(
    String text,
    TextStyle style, {
    double gapAfter = 4,
    double reserveBelow = 0,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout(maxWidth: innerWidth);
    _disposers.add(tp.dispose);

    final double h = tp.height + gapAfter;
    if (hasContentOnCurrentPage && _usedH + h + reserveBelow > maxHeight) {
      startNewPage();
    }
    pages.last.add(
      _HaddadPdfOp(
        height: h,
        paint: (canvas, y) {
          tp.paint(
            canvas,
            Offset(
              HaddadExportService._contentRect.left +
                  (innerWidth - tp.width) / 2,
              y,
            ),
          );
        },
      ),
    );
    _usedH += h;
  }

  void addRichParagraph(
    List<InlineSpan> spans, {
    TextAlign align = TextAlign.justify,
    double gapAfter = 8,
    double reserveBelow = 0,
  }) {
    final tp = TextPainter(
      text: TextSpan(children: spans),
      textDirection: TextDirection.rtl,
      textAlign: align,
    )..layout(maxWidth: innerWidth);
    _disposers.add(tp.dispose);

    final double h = tp.height + gapAfter;
    if (hasContentOnCurrentPage && _usedH + h + reserveBelow > maxHeight) {
      startNewPage();
    }
    pages.last.add(
      _HaddadPdfOp(
        height: h,
        paint: (canvas, y) {
          tp.paint(canvas, Offset(HaddadExportService._contentRect.left, y));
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
    final double h = para.height + gapAfter;
    if (hasContentOnCurrentPage && _usedH + para.height > maxHeight) {
      startNewPage();
    }
    pages.last.add(
      _HaddadPdfOp(
        height: h,
        paint: (canvas, y) {
          para.paint(canvas, Offset(HaddadExportService._contentRect.left, y));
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
