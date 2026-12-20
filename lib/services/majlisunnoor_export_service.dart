import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/majlisunnoor_baith_data.dart';
import '../data/majlisunnoor_data.dart';
import '../widgets/ornate_marker_widgets.dart';
import 'export_service.dart';

/// Builds a high-DPI 9:16 mobile portrait PDF booklet of Majlisunnoor using
/// Flutter's Skia text shaper with custom vector ayah rosettes, uniform Dua
/// pause medallions, two-column Badriyyeen Baith alignment, and large readable
/// Arabic typography sized cleanly for mobile screens.
class MajlisunnoorExportService {
  MajlisunnoorExportService._();

  static const double _pageW = 396.0;
  static const double _pageH = 704.0; // Exact 9:16 mobile portrait aspect ratio
  static const double _pixelRatio = 3.0; // 1188 x 2112 px crisp mobile pages

  static const Rect _outerRect = Rect.fromLTWH(10, 12, _pageW - 20, _pageH - 28);
  static const Rect _contentRect = Rect.fromLTWH(22, 34, _pageW - 44, _pageH - 68);

  static const Color _borderEmerald = Color(0xFF059669);
  static const Color _headingEmerald = Color(0xFF047857);
  static const Color _crimsonRed = Color(0xFFB91C1C);
  static const Color _basmalahBlue = Color(0xFF1D4ED8);
  static const Color _inkBlack = Color(0xFF111827);
  static const Color _dividerGray = Color(0xFFCBD5E1);

  static Future<Uint8List> buildMajlisunnoorPdf({
    String arabicFontFamily = 'UthmanicHafs',
  }) async {
    final builder = _MobileBookletBuilder(
      innerWidth: _contentRect.width,
      maxHeight: _contentRect.height,
    );

    try {
      // 1. Title & Opening Surahs (Fatiha 7x, Ikhlas, Falaq, Nas)
      builder.addCentered(
        MajlisunnoorCatalog.bookletTitleArabic,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 30,
          fontWeight: FontWeight.w700,
          color: _headingEmerald,
          height: 1.32,
        ),
        gapAfter: 6,
        reserveBelow: 110,
      );

      _addSurahBlock(
        builder,
        MajlisunnoorCatalog.openingFatiha,
        fontFamily: arabicFontFamily,
        fontSize: 20.5,
        showTitle: true,
      );
      builder.addSpacer(8);
      _addSurahBlock(
        builder,
        MajlisunnoorCatalog.openingIkhlas,
        fontFamily: arabicFontFamily,
        fontSize: 20.5,
      );
      builder.addSpacer(8);
      _addSurahBlock(
        builder,
        MajlisunnoorCatalog.openingFalaq,
        fontFamily: arabicFontFamily,
        fontSize: 20.5,
      );
      builder.addSpacer(8);
      _addSurahBlock(
        builder,
        MajlisunnoorCatalog.openingNas,
        fontFamily: arabicFontFamily,
        fontSize: 20.5,
      );

      // 2. Opening Dua (dynamic sentence pagination with vector medallions)
      builder.addSpacer(10);
      _addPaginatedDua(
        builder,
        MajlisunnoorCatalog.openingDua,
        fontSize: 20.4,
      );

      // 3. Badriyyeen Baith (starts on fresh page, dynamically packed 2-col RTL)
      builder.startNewPage();
      builder.addCentered(
        MajlisunnoorBaithCatalog.openingBasmalah,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: _basmalahBlue,
          height: 1.45,
        ),
        gapAfter: 6,
        reserveBelow: 72,
      );
      _addBadriyyeenSection(builder);

      // 4. Pre-Yaseen Fatiha + Surah Yaseen (1-83)
      builder.startNewPage();
      _addSurahBlock(
        builder,
        MajlisunnoorCatalog.preYaseenFatiha,
        fontFamily: arabicFontFamily,
        fontSize: 20.0,
        showTitle: true,
      );
      builder.addSpacer(8);
      builder.addCentered(
        MajlisunnoorCatalog.surahYaseen.basmalah!,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 18.0,
          fontWeight: FontWeight.w700,
          color: _crimsonRed,
          height: 1.45,
        ),
        gapAfter: 6,
        reserveBelow: 90,
      );
      _addPaginatedAyahs(
        builder,
        MajlisunnoorCatalog.surahYaseen.ayahs,
        fontFamily: arabicFontFamily,
        fontSize: 20.5,
        badgeSize: 19.5,
      );

      // 5. Concluding Surahs: Ikhlas (3x), Falaq (1x), Nas (1x)
      builder.startNewPage();
      _addSurahBlock(
        builder,
        MajlisunnoorCatalog.closingIkhlas,
        fontFamily: arabicFontFamily,
        fontSize: 20.5,
      );
      builder.addSpacer(10);
      _addSurahBlock(
        builder,
        MajlisunnoorCatalog.closingFalaq,
        fontFamily: arabicFontFamily,
        fontSize: 20.5,
      );
      builder.addSpacer(10);
      _addSurahBlock(
        builder,
        MajlisunnoorCatalog.closingNas,
        fontFamily: arabicFontFamily,
        fontSize: 20.5,
      );

      // 6. Closing Salawat & Khatm Dua
      builder.startNewPage();
      _addPaginatedDua(
        builder,
        MajlisunnoorCatalog.closingDua,
        fontSize: 20.4,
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
    final bytes = await buildMajlisunnoorPdf(
      arabicFontFamily: arabicFontFamily,
    );
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: 'Majlisunnoor_Ibadia',
    );
  }

  static Future<bool> sharePdf({
    String arabicFontFamily = 'UthmanicHafs',
    required String title,
  }) async {
    final bytes = await buildMajlisunnoorPdf(
      arabicFontFamily: arabicFontFamily,
    );
    return ExportService.sharePdfBytes(
      bytes: bytes,
      baseName: 'Majlisunnoor_Ibadia',
      title: title,
    );
  }

  static void _addSurahBlock(
    _MobileBookletBuilder builder,
    MajlisSurahBlock block, {
    required String fontFamily,
    required double fontSize,
    bool showTitle = false,
  }) {
    if (showTitle) {
      final title = block.repeatCount > 1
          ? '${block.titleArabic} (${MajlisunnoorCatalog.toArabicDigits(block.repeatCount)})'
          : block.titleArabic;
      builder.addCentered(
        title,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 21,
          fontWeight: FontWeight.w700,
          color: _crimsonRed,
          height: 1.38,
        ),
        gapAfter: 4,
        reserveBelow: 100,
      );
    }
    if (block.basmalah != null && block.basmalah!.isNotEmpty) {
      builder.addCentered(
        block.basmalah!,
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
      ayahs: block.ayahs,
      verseStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: fontSize,
        height: 1.90,
        color: _inkBlack,
      ),
      maxWidth: _contentRect.width,
      badgeSize: fontSize * 0.94,
      ringColor: _crimsonRed,
      textColor: _crimsonRed,
      repeatLabelArabic: block.repeatLabelArabic,
      repeatLabelStyle: const TextStyle(
        fontFamily: 'Amiri',
        fontSize: 17.5,
        fontWeight: FontWeight.w700,
        color: _crimsonRed,
        height: 1.90,
      ),
    );
    builder.addParagraph(para, gapAfter: 6);
  }

  static void _addPaginatedAyahs(
    _MobileBookletBuilder builder,
    List<MajlisAyah> ayahs, {
    required String fontFamily,
    required double fontSize,
    required double badgeSize,
  }) {
    final verseStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      height: 1.92,
      color: _inkBlack,
    );

    int start = 0;
    while (start < ayahs.length) {
      if (builder.hasContentOnCurrentPage && builder.remaining < 84) {
        builder.startNewPage();
      }
      final double budget = builder.remaining;

      // Binary search for max ayahs that fit in remaining page budget
      int lo = start + 1;
      int hi = ayahs.length;
      MeasuredPdfParagraph? chosen;
      int chosenEnd = lo;

      final firstAttempt = MeasuredPdfParagraph.fromAyahs(
        ayahs: ayahs.sublist(start, lo),
        verseStyle: verseStyle,
        maxWidth: _contentRect.width,
        badgeSize: badgeSize,
        ringColor: _crimsonRed,
        textColor: _crimsonRed,
      );
      if (firstAttempt.height > budget && builder.hasContentOnCurrentPage) {
        firstAttempt.dispose();
        builder.startNewPage();
        continue;
      }
      chosen = firstAttempt;
      chosenEnd = lo;

      if (lo < hi) {
        final fullAttempt = MeasuredPdfParagraph.fromAyahs(
          ayahs: ayahs.sublist(start, hi),
          verseStyle: verseStyle,
          maxWidth: _contentRect.width,
          badgeSize: badgeSize,
          ringColor: _crimsonRed,
          textColor: _crimsonRed,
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
            final candidate = MeasuredPdfParagraph.fromAyahs(
              ayahs: ayahs.sublist(start, mid),
              verseStyle: verseStyle,
              maxWidth: _contentRect.width,
              badgeSize: badgeSize,
              ringColor: _crimsonRed,
              textColor: _crimsonRed,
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

      builder.addParagraph(chosen!, gapAfter: 4);
      start = chosenEnd;
      if (start < ayahs.length) {
        builder.startNewPage();
      }
    }
  }

  static void _addPaginatedDua(
    _MobileBookletBuilder builder,
    MajlisDuaBlock dua, {
    required double fontSize,
  }) {
    builder.addCentered(
      dua.titleArabic,
      const TextStyle(
        fontFamily: 'Amiri',
        fontSize: 25,
        fontWeight: FontWeight.w700,
        color: _crimsonRed,
        height: 1.35,
      ),
      gapAfter: 6,
      reserveBelow: 95,
    );

    final rawClauses = dua.text
        .split(' ۝ ')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .map((c) => c.endsWith('۝') ? c : '$c ۝')
        .toList(growable: false);

    final bodyStyle = TextStyle(
      fontFamily: 'Amiri',
      fontSize: fontSize,
      height: 1.90,
      color: _inkBlack,
    );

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
        badgeSize: fontSize * 0.90,
        ringColor: _headingEmerald,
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
          badgeSize: fontSize * 0.90,
          ringColor: _headingEmerald,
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
              badgeSize: fontSize * 0.90,
              ringColor: _headingEmerald,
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

      builder.addParagraph(chosen!, gapAfter: 6);
      start = chosenEnd;
      if (start < rawClauses.length) {
        builder.startNewPage();
      }
    }

    if (dua.closingCalligraphyArabic != null &&
        dua.closingCalligraphyArabic!.isNotEmpty) {
      builder.addSpacer(14);
      builder.addCentered(
        dua.closingCalligraphyArabic!,
        const TextStyle(
          fontFamily: 'Amiri',
          fontSize: 23,
          fontWeight: FontWeight.w700,
          color: _headingEmerald,
          height: 1.5,
        ),
        gapAfter: 4,
      );
    }
  }

  static void _addBadriyyeenSection(_MobileBookletBuilder builder) {
    final double colW = (_contentRect.width - 14) / 2;
    final double rightColLeft = _contentRect.right - colW;
    final double leftColLeft = _contentRect.left;
    final double centerX = _contentRect.left + _contentRect.width / 2;

    _MeasuredBaithBlock measureBlock(
      List<MajlisBaithLine> lines, {
      required bool isRed,
      required bool isArabiMalayalam,
      required bool hasTopRedDivider,
      required bool drawBottomDoubleRule,
    }) {
      final Color ink = isRed ? _crimsonRed : _inkBlack;
      final String family = isArabiMalayalam ? 'IbadiaArabiMalayalam' : 'Amiri';
      final style = TextStyle(
        fontFamily: family,
        fontSize: 15.0,
        fontWeight: FontWeight.w700,
        height: 1.60,
        color: ink,
      );

      final rows = <({TextPainter right, TextPainter left, double h})>[];
      double rowsHeight = 0;
      for (final line in lines) {
        final rightTp = TextPainter(
          text: TextSpan(text: line.right, style: style),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        )..layout(maxWidth: colW);
        final leftTp = TextPainter(
          text: TextSpan(text: line.left, style: style),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        )..layout(maxWidth: colW);
        final rowH =
            (rightTp.height > leftTp.height ? rightTp.height : leftTp.height) +
                3;
        rows.add((right: rightTp, left: leftTp, h: rowH));
        rowsHeight += rowH;
      }

      return _MeasuredBaithBlock(
        rows: rows,
        rowsHeight: rowsHeight,
        hasTopRedDivider: hasTopRedDivider,
        drawBottomDoubleRule: drawBottomDoubleRule,
      );
    }

    final blocks = <_MeasuredBaithBlock>[
      measureBlock(
        MajlisunnoorBaithCatalog.tahlilBanner,
        isRed: true,
        isArabiMalayalam: false,
        hasTopRedDivider: false,
        drawBottomDoubleRule: true,
      ),
      for (final stanza in MajlisunnoorBaithCatalog.stanzas)
        measureBlock(
          stanza.lines,
          isRed: stanza.isRed,
          isArabiMalayalam: stanza.isArabiMalayalam,
          hasTopRedDivider: stanza.hasTopRedDivider,
          drawBottomDoubleRule: false,
        ),
    ];

    for (final b in blocks) {
      builder.addDisposer(b.dispose);
    }

    // Group measured blocks dynamically into 9:16 pages, drawing each page's
    // continuous center vertical column line cleanly.
    int idx = 0;
    while (idx < blocks.length) {
      final double avail = builder.remaining;
      final pageGroup = <_MeasuredBaithBlock>[];
      double groupH = 0;

      while (idx < blocks.length) {
        final b = blocks[idx];
        final bool isFirstInGroup = pageGroup.isEmpty;
        final double extraTop =
            b.hasTopRedDivider && !isFirstInGroup ? 5.0 : 2.0;
        final double extraBottom = b.drawBottomDoubleRule ? 9.0 : 6.0;
        final double needed = extraTop + b.rowsHeight + extraBottom;

        if (!isFirstInGroup && groupH + needed > avail) {
          break;
        }
        if (isFirstInGroup &&
            builder.hasContentOnCurrentPage &&
            needed > avail) {
          break;
        }
        pageGroup.add(b);
        groupH += needed;
        idx++;
      }

      if (pageGroup.isEmpty) {
        builder.startNewPage();
        continue;
      }

      final snapshot = List<_MeasuredBaithBlock>.from(pageGroup);
      builder.addRawOp(groupH, (canvas, startY) {
        double y = startY;
        final double lineTop = y + 2;
        double lastContentBottom = lineTop;

        for (int i = 0; i < snapshot.length; i++) {
          final b = snapshot[i];
          if (b.hasTopRedDivider && i > 0) {
            canvas.drawLine(
              Offset(_contentRect.left + 4, y - 1),
              Offset(_contentRect.right - 4, y - 1),
              Paint()
                ..color = _crimsonRed.withValues(alpha: 0.75)
                ..strokeWidth = 1.2,
            );
            y += 5;
          } else {
            y += 2;
          }

          for (final row in b.rows) {
            row.right.paint(
              canvas,
              Offset(rightColLeft + (colW - row.right.width) / 2, y),
            );
            row.left.paint(
              canvas,
              Offset(leftColLeft + (colW - row.left.width) / 2, y),
            );
            y += row.h;
          }
          lastContentBottom = y - 1;

          if (b.drawBottomDoubleRule) {
            y += 3;
            canvas.drawLine(
              Offset(_contentRect.left, y),
              Offset(_contentRect.right, y),
              Paint()
                ..color = _inkBlack.withValues(alpha: 0.55)
                ..strokeWidth = 0.8,
            );
            canvas.drawLine(
              Offset(_contentRect.left, y + 2.5),
              Offset(_contentRect.right, y + 2.5),
              Paint()
                ..color = _inkBlack.withValues(alpha: 0.55)
                ..strokeWidth = 0.8,
            );
            y += 6;
          } else if (i < snapshot.length - 1) {
            y += 2;
            canvas.drawLine(
              Offset(_contentRect.left, y),
              Offset(_contentRect.right, y),
              Paint()
                ..color = _dividerGray
                ..strokeWidth = 0.8,
            );
            y += 4;
          } else {
            y += 6;
          }
        }

        // Single clean vertical divider down the center of this page's stanzas
        canvas.drawLine(
          Offset(centerX, lineTop),
          Offset(centerX, lastContentBottom),
          Paint()
            ..color = _dividerGray
            ..strokeWidth = 0.8,
        );
      });

      if (idx < blocks.length) {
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
        ..color = _borderEmerald
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    final innerFrame = _outerRect.deflate(5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(innerFrame, const Radius.circular(8)),
      Paint()
        ..color = _borderEmerald.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    final pageLabel = MajlisunnoorCatalog.toArabicDigits(pageNumber);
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
        ..color = _borderEmerald
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    numTp.paint(
      canvas,
      Offset(
        (_pageW - numTp.width) / 2,
        5 + (20 - numTp.height) / 2,
      ),
    );
    numTp.dispose();

    final footerTp = TextPainter(
      text: const TextSpan(
        text: 'Ibadia • مَجْلِسُ النُّورْ',
        style: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontSize: 9.5,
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
        ..color = _borderEmerald.withValues(alpha: 0.65)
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
        throw Exception('Failed to encode Majlisunnoor page PNG');
      }
      return bd.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }
}

class _PdfOp {
  final double height;
  final void Function(Canvas canvas, double y) paint;

  const _PdfOp({required this.height, required this.paint});
}

class _MeasuredBaithBlock {
  final List<({TextPainter right, TextPainter left, double h})> rows;
  final double rowsHeight;
  final bool hasTopRedDivider;
  final bool drawBottomDoubleRule;

  const _MeasuredBaithBlock({
    required this.rows,
    required this.rowsHeight,
    required this.hasTopRedDivider,
    required this.drawBottomDoubleRule,
  });

  void dispose() {
    for (final row in rows) {
      row.right.dispose();
      row.left.dispose();
    }
  }
}

class _MobileBookletBuilder {
  final double innerWidth;
  final double maxHeight;
  final List<List<_PdfOp>> pages = [[]];
  final List<VoidCallback> _disposers = [];
  double _usedH = 0;

  _MobileBookletBuilder({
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
    pages.last.add(_PdfOp(height: h, paint: (_, __) {}));
    _usedH += h;
  }

  void addRawOp(double h, void Function(Canvas, double) paint) {
    if (hasContentOnCurrentPage && _usedH + h > maxHeight) {
      startNewPage();
    }
    pages.last.add(_PdfOp(height: h, paint: paint));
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
      _PdfOp(
        height: h,
        paint: (canvas, y) {
          tp.paint(
            canvas,
            Offset(
              MajlisunnoorExportService._contentRect.left +
                  (innerWidth - tp.width) / 2,
              y,
            ),
          );
        },
      ),
    );
    _usedH += h;
  }

  void addParagraph(
    MeasuredPdfParagraph para, {
    double gapAfter = 6,
  }) {
    _disposers.add(para.dispose);
    final double h = para.height + gapAfter;
    if (hasContentOnCurrentPage && _usedH + para.height > maxHeight) {
      startNewPage();
    }
    pages.last.add(
      _PdfOp(
        height: h,
        paint: (canvas, y) {
          para.paint(
            canvas,
            Offset(MajlisunnoorExportService._contentRect.left, y),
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
