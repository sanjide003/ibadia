import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/majlisunnoor_data.dart';

/// Shared custom-painted Islamic vector ornaments for both interactive Flutter UI
/// (`WidgetSpan`) and high-DPI offscreen Skia PDF rendering:
/// - [paintAyahRosette] draws an ornate scalloped rosette containing the Arabic-Indic
///   ayah number (`١`, `٨٣`, `٢٥٥`...).
/// - [paintDuaPauseMedallion] draws a uniform circular scalloped jewel medallion for
///   Dua & blessing clause pauses (`۝`).
class OrnateMarkerPainter {
  OrnateMarkerPainter._();

  static void paintAyahRosette(
    Canvas canvas,
    Rect rect, {
    required int ayahNumber,
    required Color ringColor,
    required Color textColor,
    Color? fillColor,
  }) {
    final double side = math.min(rect.width, rect.height);
    if (side <= 2) return;
    final Offset center = rect.center;
    final double outerR = side * 0.48;
    final double innerR = side * 0.34;

    final Path rosette = _buildScallopedRosettePath(
      center: center,
      outerRadius: outerR,
      valleyRadius: outerR * 0.84,
      lobes: 8,
    );

    canvas.drawPath(
      rosette,
      Paint()
        ..color = fillColor ?? ringColor.withValues(alpha: 0.11)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      rosette,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = (side * 0.062).clamp(1.0, 2.4)
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..color = ringColor.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (side * 0.042).clamp(0.75, 1.6),
    );

    final String digits = MajlisunnoorCatalog.toArabicDigits(ayahNumber);
    final double digitFactor = digits.length >= 3
        ? 0.34
        : (digits.length == 2 ? 0.40 : 0.48);

    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: digits,
        style: TextStyle(
          fontFamily: 'Amiri',
          fontSize: (side * digitFactor).clamp(7.0, 24.0),
          fontWeight: FontWeight.w700,
          color: textColor,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout();

    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2 + side * 0.02),
    );
    tp.dispose();
  }

  static void paintDuaPauseMedallion(
    Canvas canvas,
    Rect rect, {
    required Color ringColor,
    Color? fillColor,
  }) {
    final double side = math.min(rect.width, rect.height);
    if (side <= 2) return;
    final Offset center = rect.center;
    final double outerR = side * 0.45;
    final double innerR = side * 0.30;

    final Path rosette = _buildScallopedRosettePath(
      center: center,
      outerRadius: outerR,
      valleyRadius: outerR * 0.83,
      lobes: 8,
    );

    canvas.drawPath(
      rosette,
      Paint()
        ..color = fillColor ?? ringColor.withValues(alpha: 0.10)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      rosette,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = (side * 0.065).clamp(1.0, 2.2)
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..color = ringColor.withValues(alpha: 0.80)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (side * 0.042).clamp(0.75, 1.5),
    );

    // Central 4-point Islamic star jewel
    final double starOuter = side * 0.16;
    final double starInner = side * 0.065;
    final Path star = Path();
    for (int i = 0; i < 8; i++) {
      final double angle = -math.pi / 2 + (i * math.pi / 4);
      final double r = i.isEven ? starOuter : starInner;
      final Offset p = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      if (i == 0) {
        star.moveTo(p.dx, p.dy);
      } else {
        star.lineTo(p.dx, p.dy);
      }
    }
    star.close();
    canvas.drawPath(
      star,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.fill,
    );
  }

  static Path _buildScallopedRosettePath({
    required Offset center,
    required double outerRadius,
    required double valleyRadius,
    required int lobes,
  }) {
    final Path path = Path();
    final double step = (2 * math.pi) / lobes;
    for (int i = 0; i < lobes; i++) {
      final double a0 = i * step - math.pi / 2;
      final double aMid = a0 + step * 0.5;
      final double a1 = a0 + step;

      final Offset p0 = Offset(
        center.dx + valleyRadius * math.cos(a0),
        center.dy + valleyRadius * math.sin(a0),
      );
      final Offset ctrl = Offset(
        center.dx + outerRadius * 1.07 * math.cos(aMid),
        center.dy + outerRadius * 1.07 * math.sin(aMid),
      );
      final Offset p1 = Offset(
        center.dx + valleyRadius * math.cos(a1),
        center.dy + valleyRadius * math.sin(a1),
      );
      if (i == 0) {
        path.moveTo(p0.dx, p0.dy);
      }
      path.quadraticBezierTo(ctrl.dx, ctrl.dy, p1.dx, p1.dy);
    }
    path.close();
    return path;
  }
}

class OrnateAyahMarkerBadge extends StatelessWidget {
  final int ayahNumber;
  final double size;
  final Color ringColor;
  final Color textColor;
  final Color? fillColor;

  const OrnateAyahMarkerBadge({
    super.key,
    required this.ayahNumber,
    required this.size,
    required this.ringColor,
    required this.textColor,
    this.fillColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: (size * 0.16).clamp(3.0, 8.0)),
      child: CustomPaint(
        size: Size.square(size),
        painter: _AyahRosetteCustomPainter(
          ayahNumber: ayahNumber,
          ringColor: ringColor,
          textColor: textColor,
          fillColor: fillColor,
        ),
      ),
    );
  }
}

class OrnateDuaPauseBadge extends StatelessWidget {
  final double size;
  final Color ringColor;
  final Color? fillColor;

  const OrnateDuaPauseBadge({
    super.key,
    required this.size,
    required this.ringColor,
    this.fillColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: (size * 0.16).clamp(3.0, 8.0)),
      child: CustomPaint(
        size: Size.square(size),
        painter: _DuaMedallionCustomPainter(
          ringColor: ringColor,
          fillColor: fillColor,
        ),
      ),
    );
  }
}

class _AyahRosetteCustomPainter extends CustomPainter {
  final int ayahNumber;
  final Color ringColor;
  final Color textColor;
  final Color? fillColor;

  const _AyahRosetteCustomPainter({
    required this.ayahNumber,
    required this.ringColor,
    required this.textColor,
    this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    OrnateMarkerPainter.paintAyahRosette(
      canvas,
      Offset.zero & size,
      ayahNumber: ayahNumber,
      ringColor: ringColor,
      textColor: textColor,
      fillColor: fillColor,
    );
  }

  @override
  bool shouldRepaint(covariant _AyahRosetteCustomPainter oldDelegate) {
    return oldDelegate.ayahNumber != ayahNumber ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.textColor != textColor ||
        oldDelegate.fillColor != fillColor;
  }
}

class _DuaMedallionCustomPainter extends CustomPainter {
  final Color ringColor;
  final Color? fillColor;

  const _DuaMedallionCustomPainter({
    required this.ringColor,
    this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    OrnateMarkerPainter.paintDuaPauseMedallion(
      canvas,
      Offset.zero & size,
      ringColor: ringColor,
      fillColor: fillColor,
    );
  }

  @override
  bool shouldRepaint(covariant _DuaMedallionCustomPainter oldDelegate) {
    return oldDelegate.ringColor != ringColor ||
        oldDelegate.fillColor != fillColor;
  }
}

/// Builds interactive Flutter [InlineSpan]s for a Quran passage with custom
/// vector numbered rosettes after each ayah.
List<InlineSpan> buildQuranAyahUiSpans({
  required List<MajlisAyah> ayahs,
  required String Function(String text) transformText,
  required TextStyle verseStyle,
  required double badgeSize,
  required Color ringColor,
  required Color textColor,
  Color? fillColor,
  String? repeatLabelArabic,
  TextStyle? repeatLabelStyle,
}) {
  final List<InlineSpan> spans = <InlineSpan>[];
  for (int i = 0; i < ayahs.length; i++) {
    final ayah = ayahs[i];
    spans.add(TextSpan(text: transformText(ayah.text), style: verseStyle));
    spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: OrnateAyahMarkerBadge(
          ayahNumber: ayah.number,
          size: badgeSize,
          ringColor: ringColor,
          textColor: textColor,
          fillColor: fillColor,
        ),
      ),
    );
    if (i < ayahs.length - 1) {
      spans.add(TextSpan(text: ' ', style: verseStyle));
    }
  }
  if (repeatLabelArabic != null &&
      repeatLabelArabic.isNotEmpty &&
      repeatLabelStyle != null) {
    spans.add(
      TextSpan(text: ' ($repeatLabelArabic)', style: repeatLabelStyle),
    );
  }
  return spans;
}

/// Builds interactive Flutter [InlineSpan]s replacing every `۝` with a uniform
/// vector Dua pause medallion.
List<InlineSpan> buildDuaPauseUiSpans({
  required String text,
  required TextStyle bodyStyle,
  required double badgeSize,
  required Color ringColor,
  Color? fillColor,
}) {
  final List<String> parts = text.split('۝');
  final List<InlineSpan> spans = <InlineSpan>[];
  for (int i = 0; i < parts.length; i++) {
    if (parts[i].isNotEmpty) {
      spans.add(TextSpan(text: parts[i], style: bodyStyle));
    }
    if (i < parts.length - 1) {
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: OrnateDuaPauseBadge(
            size: badgeSize,
            ringColor: ringColor,
            fillColor: fillColor,
          ),
        ),
      );
    }
  }
  return spans;
}

/// Specification for an inline vector ornament painted inside an offscreen
/// PDF [MeasuredPdfParagraph].
sealed class PdfInlineOrnament {
  final double badgeSize;
  final double horizontalGap;
  final Color ringColor;
  final Color? fillColor;

  const PdfInlineOrnament({
    required this.badgeSize,
    required this.horizontalGap,
    required this.ringColor,
    this.fillColor,
  });

  Size get placeholderSize => Size(badgeSize + horizontalGap * 2, badgeSize);
}

class PdfAyahOrnament extends PdfInlineOrnament {
  final int ayahNumber;
  final Color textColor;

  const PdfAyahOrnament({
    required this.ayahNumber,
    required super.badgeSize,
    required super.ringColor,
    required this.textColor,
    super.fillColor,
    super.horizontalGap = 3.5,
  });
}

class PdfDuaPauseOrnament extends PdfInlineOrnament {
  const PdfDuaPauseOrnament({
    required super.badgeSize,
    required super.ringColor,
    super.fillColor,
    super.horizontalGap = 3.0,
  });
}

/// Offscreen Skia paragraph supporting exact inline vector ayah rosettes & Dua
/// medallions positioned via [TextPainter.setPlaceholderDimensions] +
/// [TextPainter.inlinePlaceholderBoxes].
class MeasuredPdfParagraph {
  final TextPainter painter;
  final List<PdfInlineOrnament> ornaments;

  const MeasuredPdfParagraph._({
    required this.painter,
    required this.ornaments,
  });

  double get height => painter.height;

  factory MeasuredPdfParagraph.layout({
    required List<InlineSpan> spans,
    required List<PdfInlineOrnament> ornaments,
    required double maxWidth,
    TextAlign textAlign = TextAlign.justify,
  }) {
    final tp = TextPainter(
      text: TextSpan(children: spans),
      textDirection: TextDirection.rtl,
      textAlign: textAlign,
    );
    if (ornaments.isNotEmpty) {
      tp.setPlaceholderDimensions([
        for (final o in ornaments)
          PlaceholderDimensions(
            size: o.placeholderSize,
            alignment: ui.PlaceholderAlignment.middle,
            baseline: TextBaseline.alphabetic,
          ),
      ]);
    }
    tp.layout(maxWidth: maxWidth);
    return MeasuredPdfParagraph._(painter: tp, ornaments: ornaments);
  }

  factory MeasuredPdfParagraph.fromAyahs({
    required List<MajlisAyah> ayahs,
    required TextStyle verseStyle,
    required double maxWidth,
    required double badgeSize,
    required Color ringColor,
    required Color textColor,
    Color? fillColor,
    String? repeatLabelArabic,
    TextStyle? repeatLabelStyle,
    TextAlign textAlign = TextAlign.justify,
  }) {
    final spans = <InlineSpan>[];
    final ornaments = <PdfInlineOrnament>[];
    for (int i = 0; i < ayahs.length; i++) {
      final a = ayahs[i];
      spans.add(TextSpan(text: a.text, style: verseStyle));
      spans.add(
        const WidgetSpan(
          alignment: ui.PlaceholderAlignment.middle,
          child: SizedBox.shrink(),
        ),
      );
      ornaments.add(
        PdfAyahOrnament(
          ayahNumber: a.number,
          badgeSize: badgeSize,
          ringColor: ringColor,
          textColor: textColor,
          fillColor: fillColor,
        ),
      );
      if (i < ayahs.length - 1) {
        spans.add(TextSpan(text: ' ', style: verseStyle));
      }
    }
    if (repeatLabelArabic != null &&
        repeatLabelArabic.isNotEmpty &&
        repeatLabelStyle != null) {
      spans.add(
        TextSpan(text: ' ($repeatLabelArabic)', style: repeatLabelStyle),
      );
    }
    return MeasuredPdfParagraph.layout(
      spans: spans,
      ornaments: ornaments,
      maxWidth: maxWidth,
      textAlign: textAlign,
    );
  }

  factory MeasuredPdfParagraph.fromDuaMarkerText({
    required String text,
    required TextStyle bodyStyle,
    required double maxWidth,
    required double badgeSize,
    required Color ringColor,
    Color? fillColor,
    List<InlineSpan> trailingSpans = const [],
    TextAlign textAlign = TextAlign.justify,
  }) {
    final parts = text.split('۝');
    final spans = <InlineSpan>[];
    final ornaments = <PdfInlineOrnament>[];
    for (int i = 0; i < parts.length; i++) {
      if (parts[i].isNotEmpty) {
        spans.add(TextSpan(text: parts[i], style: bodyStyle));
      }
      if (i < parts.length - 1) {
        spans.add(
          const WidgetSpan(
            alignment: ui.PlaceholderAlignment.middle,
            child: SizedBox.shrink(),
          ),
        );
        ornaments.add(
          PdfDuaPauseOrnament(
            badgeSize: badgeSize,
            ringColor: ringColor,
            fillColor: fillColor,
          ),
        );
      }
    }
    if (trailingSpans.isNotEmpty) {
      spans.addAll(trailingSpans);
    }
    return MeasuredPdfParagraph.layout(
      spans: spans,
      ornaments: ornaments,
      maxWidth: maxWidth,
      textAlign: textAlign,
    );
  }

  void paint(Canvas canvas, Offset origin) {
    painter.paint(canvas, origin);
    if (ornaments.isEmpty) return;
    final List<ui.TextBox> boxes =
        painter.inlinePlaceholderBoxes ?? const <ui.TextBox>[];
    final int count = math.min(ornaments.length, boxes.length);
    for (int i = 0; i < count; i++) {
      final Rect box = boxes[i].toRect().shift(origin);
      final PdfInlineOrnament o = ornaments[i];
      final Rect badgeRect = Rect.fromCenter(
        center: box.center,
        width: o.badgeSize,
        height: o.badgeSize,
      );
      switch (o) {
        case PdfAyahOrnament():
          OrnateMarkerPainter.paintAyahRosette(
            canvas,
            badgeRect,
            ayahNumber: o.ayahNumber,
            ringColor: o.ringColor,
            textColor: o.textColor,
            fillColor: o.fillColor,
          );
        case PdfDuaPauseOrnament():
          OrnateMarkerPainter.paintDuaPauseMedallion(
            canvas,
            badgeRect,
            ringColor: o.ringColor,
            fillColor: o.fillColor,
          );
      }
    }
  }

  void dispose() {
    painter.dispose();
  }
}
