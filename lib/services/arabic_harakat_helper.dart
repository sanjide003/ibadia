import 'dart:math' as math;
import 'dart:ui';

class ArabicGraphemeCluster {
  final int index;
  final String baseText;
  final String marks;
  final bool isArabicBase;

  const ArabicGraphemeCluster({
    required this.index,
    required this.baseText,
    required this.marks,
    required this.isArabicBase,
  });

  String get combined => '$baseText$marks';
}

class ArabicWordEditResult {
  final String text;
  final int cursorClusterIndex;

  const ArabicWordEditResult({
    required this.text,
    required this.cursorClusterIndex,
  });
}

class ArabicHarakatHelper {
  ArabicHarakatHelper._();

  static const String fatha = '\u064E';
  static const String kasra = '\u0650';
  static const String damma = '\u064F';
  static const String sukun = '\u0652';
  static const String shadda = '\u0651';
  static const String fathatan = '\u064B';
  static const String kasratan = '\u064D';
  static const String dammatan = '\u064C';
  static const String quranSukun = '\u06E1';
  static const String superscriptAlif = '\u0670';
  static const String maddah = '\u0653';
  static const String hamzaAbove = '\u0654';
  static const String hamzaBelow = '\u0655';
  static const String invertedDamma = '\u0657';
  static const String noonGhunnaMark = '\u0658';
  static const String smallVAbove = '\u065A';
  static const String invertedSmallVAbove = '\u065B';
  static const String subscriptAlifArabiMal = '\u08E3';

  static bool isCombiningArabicMark(int codeUnit) {
    return (codeUnit >= 0x0610 && codeUnit <= 0x061A) ||
        (codeUnit >= 0x064B && codeUnit <= 0x065F) ||
        codeUnit == 0x0670 ||
        (codeUnit >= 0x06D6 && codeUnit <= 0x06ED) ||
        (codeUnit >= 0x08D3 && codeUnit <= 0x08FF);
  }

  static bool isCombiningString(String value) {
    if (value.isEmpty) return false;
    return value.runes.every(isCombiningArabicMark);
  }

  static bool isArabicBaseRune(int rune) {
    return (rune >= 0x0620 && rune <= 0x064A) ||
        (rune >= 0x066E && rune <= 0x06D5 && rune != 0x0670) ||
        (rune >= 0x06EE && rune <= 0x06FF) ||
        (rune >= 0x0750 && rune <= 0x077F) ||
        (rune >= 0x08A0 && rune <= 0x08CF);
  }

  static List<ArabicGraphemeCluster> splitIntoClusters(String text) {
    final clusters = <ArabicGraphemeCluster>[];
    final runes = text.runes.toList();
    int i = 0;
    while (i < runes.length) {
      final int baseRune = runes[i];
      final String baseStr = String.fromCharCode(baseRune);
      final markBuf = StringBuffer();
      i++;
      while (i < runes.length && isCombiningArabicMark(runes[i])) {
        markBuf.writeCharCode(runes[i]);
        i++;
      }
      clusters.add(
        ArabicGraphemeCluster(
          index: clusters.length,
          baseText: baseStr,
          marks: markBuf.toString(),
          isArabicBase: isArabicBaseRune(baseRune),
        ),
      );
    }
    return clusters;
  }

  static const Set<String> aspiratedBaseLetters = {
    '\u06A9', // ک
    '\u06AF', // گ
    '\u0686', // چ
    '\u062C', // ج
    '\u068A', // ڊ
    '\u0697', // ڗ
    '\u062A', // ت
    '\u062F', // د
    '\u067E', // پ
    '\u0628', // ب
  };

  /// Smart Harakat attachment onto a specific [clusterIndex].
  /// Keeps Shadda (`ّ`) compatible with any short vowel (`َ ِ ُ ً ٍ ٌ ْ ...`),
  /// replaces mutually exclusive vowel signs cleanly instead of stacking
  /// conflicting vowels, and toggles off if tapping the exact same mark.
  /// If [clusterIndex] points to `ھ` (`\u06BE`) preceded by an aspirated base
  /// consonant, redirects the mark onto the preceding base consonant.
  static ArabicWordEditResult applyHarakatAtCluster(
    String text,
    int clusterIndex,
    String mark,
  ) {
    final clusters = splitIntoClusters(text);
    if (clusters.isEmpty) {
      return ArabicWordEditResult(text: text, cursorClusterIndex: 0);
    }
    final int safeIdx = clusterIndex.clamp(0, clusters.length - 1);
    int targetIdx = safeIdx;
    if (clusters[safeIdx].baseText == '\u06BE' &&
        safeIdx > 0 &&
        aspiratedBaseLetters.contains(clusters[safeIdx - 1].baseText)) {
      targetIdx = safeIdx - 1;
    }
    final target = clusters[targetIdx];
    if (!target.isArabicBase) {
      return ArabicWordEditResult(text: text, cursorClusterIndex: safeIdx);
    }

    final existingRunes = target.marks.runes.toList();
    final int markRune = mark.runes.first;
    final bool hasShadda = existingRunes.contains(0x0651);
    final List<int> nonShaddaMarks =
        existingRunes.where((r) => r != 0x0651).toList();

    final String nextMarks;
    if (markRune == 0x0651) {
      // Toggle Shadda while preserving any existing vowel mark
      final buf = StringBuffer();
      if (!hasShadda) buf.write(shadda);
      for (final r in nonShaddaMarks) {
        buf.writeCharCode(r);
      }
      nextMarks = buf.toString();
    } else if (nonShaddaMarks.length == 1 && nonShaddaMarks.first == markRune) {
      // Tapping the same vowel again removes that vowel
      nextMarks = hasShadda ? shadda : '';
    } else {
      // Replace short vowel cleanly (keeping Shadda first if present)
      nextMarks = '${hasShadda ? shadda : ''}$mark';
    }

    final out = StringBuffer();
    for (int i = 0; i < clusters.length; i++) {
      if (i == targetIdx) {
        out.write(target.baseText);
        out.write(nextMarks);
      } else {
        out.write(clusters[i].combined);
      }
    }
    return ArabicWordEditResult(
      text: out.toString(),
      cursorClusterIndex: safeIdx,
    );
  }

  static ArabicWordEditResult clearHarakatAtCluster(
    String text,
    int clusterIndex,
  ) {
    final clusters = splitIntoClusters(text);
    if (clusters.isEmpty) {
      return ArabicWordEditResult(text: text, cursorClusterIndex: 0);
    }
    final int safeIdx = clusterIndex.clamp(0, clusters.length - 1);
    int targetIdx = safeIdx;
    if (clusters[safeIdx].baseText == '\u06BE' &&
        clusters[safeIdx].marks.isEmpty &&
        safeIdx > 0 &&
        aspiratedBaseLetters.contains(clusters[safeIdx - 1].baseText)) {
      targetIdx = safeIdx - 1;
    }
    final out = StringBuffer();
    for (int i = 0; i < clusters.length; i++) {
      if (i == targetIdx) {
        out.write(clusters[i].baseText);
      } else {
        out.write(clusters[i].combined);
      }
    }
    return ArabicWordEditResult(
      text: out.toString(),
      cursorClusterIndex: safeIdx,
    );
  }

  static ArabicWordEditResult insertBaseTextAtCluster(
    String text,
    int clusterIndex,
    String insertion,
  ) {
    final clusters = splitIntoClusters(text);
    if (clusters.isEmpty) {
      final newClusters = splitIntoClusters(insertion);
      return ArabicWordEditResult(
        text: insertion,
        cursorClusterIndex: math.max(0, newClusters.length - 1),
      );
    }
    final int safeIdx = clusterIndex.clamp(0, clusters.length - 1);
    final out = StringBuffer();
    for (int i = 0; i < clusters.length; i++) {
      out.write(clusters[i].combined);
      if (i == safeIdx) {
        out.write(insertion);
      }
    }
    final insertedClusters = splitIntoClusters(insertion).length;
    return ArabicWordEditResult(
      text: out.toString(),
      cursorClusterIndex: safeIdx + math.max(1, insertedClusters),
    );
  }

  static ArabicWordEditResult backspaceAtCluster(
    String text,
    int clusterIndex,
  ) {
    final clusters = splitIntoClusters(text);
    if (clusters.isEmpty) {
      return const ArabicWordEditResult(text: '', cursorClusterIndex: 0);
    }
    final int safeIdx = clusterIndex.clamp(0, clusters.length - 1);
    final target = clusters[safeIdx];

    if (target.marks.isNotEmpty) {
      final markRunes = target.marks.runes.toList()..removeLast();
      final out = StringBuffer();
      for (int i = 0; i < clusters.length; i++) {
        if (i == safeIdx) {
          out.write(target.baseText);
          out.write(String.fromCharCodes(markRunes));
        } else {
          out.write(clusters[i].combined);
        }
      }
      return ArabicWordEditResult(
        text: out.toString(),
        cursorClusterIndex: safeIdx,
      );
    }

    final out = StringBuffer();
    for (int i = 0; i < clusters.length; i++) {
      if (i != safeIdx) {
        out.write(clusters[i].combined);
      }
    }
    final nextLen = clusters.length - 1;
    final nextCursor = nextLen <= 0 ? 0 : (safeIdx - 1).clamp(0, nextLen - 1);
    return ArabicWordEditResult(
      text: out.toString(),
      cursorClusterIndex: nextCursor,
    );
  }

  /// Analyzes handwritten strokes drawn in Arabic or Arabi-Malayalam mode.
  /// If the user drew Harakat strokes clearly above/below the main word
  /// baseline and the handwriting recognizer omitted diacritics, detects and
  /// attaches those Harakat onto the matching RTL letters of [recognizedText].
  static String attachHandwrittenHarakat({
    required String recognizedText,
    required List<List<Offset>> strokes,
  }) {
    if (strokes.isEmpty) return recognizedText;

    // 1. Handle diacritic-only gesture (e.g. user wrote ONLY a Fatha/Kasra/Damma/Shadda)
    final trimmed = recognizedText.trim();
    if (strokes.length <= 2 &&
        (trimmed.isEmpty ||
            trimmed == '-' ||
            trimmed == '_' ||
            trimmed == '/' ||
            trimmed == '\\' ||
            trimmed == ',' ||
            trimmed == '.' ||
            trimmed == '\'' ||
            trimmed == '`')) {
      final soloMark = _classifySoloDiacriticStrokes(strokes);
      if (soloMark != null) {
        return soloMark;
      }
    }

    final clusters = splitIntoClusters(recognizedText);
    final arabicIndices = <int>[
      for (int i = 0; i < clusters.length; i++)
        if (clusters[i].isArabicBase) i,
    ];
    if (arabicIndices.isEmpty) return recognizedText;

    // Compute per-stroke metrics
    final stats = <_StrokeBox>[];
    for (final pts in strokes) {
      if (pts.isEmpty) continue;
      stats.add(_StrokeBox.fromPoints(pts));
    }
    if (stats.length < 2) return recognizedText;

    // Find primary body strokes (largest spans / non-tiny strokes)
    final sortedHeights = stats.map((s) => s.height).toList()..sort();
    final sortedWidths = stats.map((s) => s.width).toList()..sort();
    final double maxSpan = stats.fold<double>(
      0.0,
      (acc, s) => math.max(acc, math.max(s.width, s.height)),
    );
    if (maxSpan < 24.0) return recognizedText;

    final primaryStrokes = stats.where((s) {
      final span = math.max(s.width, s.height);
      return span >= maxSpan * 0.34 || s.pathLength >= maxSpan * 0.55;
    }).toList();
    if (primaryStrokes.isEmpty) return recognizedText;

    double bodyMinX = double.infinity;
    double bodyMaxX = -double.infinity;
    double bodyMinY = double.infinity;
    double bodyMaxY = -double.infinity;
    for (final s in primaryStrokes) {
      if (s.minX < bodyMinX) bodyMinX = s.minX;
      if (s.maxX > bodyMaxX) bodyMaxX = s.maxX;
      if (s.minY < bodyMinY) bodyMinY = s.minY;
      if (s.maxY > bodyMaxY) bodyMaxY = s.maxY;
    }

    final double bodyHeight = math.max(24.0, bodyMaxY - bodyMinY);
    final double bodyWidth = math.max(24.0, bodyMaxX - bodyMinX);
    final double medianStrokeH = sortedHeights[sortedHeights.length ~/ 2];
    final double medianStrokeW = sortedWidths[sortedWidths.length ~/ 2];
    final double dotCeiling = math.max(12.0, bodyHeight * 0.14);

    final aboveStrokes = <_StrokeBox>[];
    final belowStrokes = <_StrokeBox>[];

    for (final s in stats) {
      if (primaryStrokes.contains(s)) continue;
      final double span = math.max(s.width, s.height);
      // Skip tiny single nuqta dots (`ب ن ت ي ...`)
      if (span <= dotCeiling && s.pathLength <= dotCeiling * 2.1) {
        continue;
      }
      // Must be compact relative to word body
      if (s.height > math.max(bodyHeight * 0.45, medianStrokeH * 1.45) ||
          s.width > math.max(bodyWidth * 0.38, medianStrokeW * 2.1)) {
        continue;
      }

      if (s.maxY <= bodyMinY + bodyHeight * 0.16 &&
          s.centerY < bodyMinY + bodyHeight * 0.10) {
        aboveStrokes.add(s);
      } else if (s.minY >= bodyMaxY - bodyHeight * 0.16 &&
          s.centerY > bodyMaxY - bodyHeight * 0.05) {
        belowStrokes.add(s);
      }
    }

    if (aboveStrokes.isEmpty && belowStrokes.isEmpty) {
      return recognizedText;
    }

    // Group vertically stacked close strokes (for Tanwin: ً or ٍ)
    final detections = <_DetectedDiacritic>[];
    final usedAbove = <int>{};
    for (int i = 0; i < aboveStrokes.length; i++) {
      if (usedAbove.contains(i)) continue;
      final a = aboveStrokes[i];
      int? pairIdx;
      for (int j = i + 1; j < aboveStrokes.length; j++) {
        if (usedAbove.contains(j)) continue;
        final b = aboveStrokes[j];
        if ((a.centerX - b.centerX).abs() <= math.max(18.0, a.width * 0.9) &&
            (a.centerY - b.centerY).abs() <= math.max(22.0, bodyHeight * 0.35)) {
          pairIdx = j;
          break;
        }
      }
      if (pairIdx != null && a.isSlantedDash && aboveStrokes[pairIdx].isSlantedDash) {
        usedAbove.add(i);
        usedAbove.add(pairIdx);
        detections.add(
          _DetectedDiacritic(
            centerX: (a.centerX + aboveStrokes[pairIdx].centerX) / 2,
            mark: fathatan,
          ),
        );
      } else {
        usedAbove.add(i);
        final mark = _classifyAboveStroke(a, bodyHeight);
        if (mark != null) {
          detections.add(_DetectedDiacritic(centerX: a.centerX, mark: mark));
        }
      }
    }

    final usedBelow = <int>{};
    for (int i = 0; i < belowStrokes.length; i++) {
      if (usedBelow.contains(i)) continue;
      final a = belowStrokes[i];
      int? pairIdx;
      for (int j = i + 1; j < belowStrokes.length; j++) {
        if (usedBelow.contains(j)) continue;
        final b = belowStrokes[j];
        if ((a.centerX - b.centerX).abs() <= math.max(18.0, a.width * 0.9) &&
            (a.centerY - b.centerY).abs() <= math.max(22.0, bodyHeight * 0.35)) {
          pairIdx = j;
          break;
        }
      }
      if (pairIdx != null && a.isSlantedDash && belowStrokes[pairIdx].isSlantedDash) {
        usedBelow.add(i);
        usedBelow.add(pairIdx);
        detections.add(
          _DetectedDiacritic(
            centerX: (a.centerX + belowStrokes[pairIdx].centerX) / 2,
            mark: kasratan,
          ),
        );
      } else if (a.isSlantedDash || a.width >= dotCeiling * 1.15) {
        usedBelow.add(i);
        detections.add(_DetectedDiacritic(centerX: a.centerX, mark: kasra));
      }
    }

    if (detections.isEmpty) return recognizedText;

    String current = recognizedText;
    final int letterCount = arabicIndices.length;

    for (final det in detections) {
      // RTL mapping: rightmost stroke (maxX) maps to index 0, leftmost (minX) to last letter
      final double rtlFraction =
          ((bodyMaxX - det.centerX) / bodyWidth).clamp(0.0, 0.9999);
      final int arabicPos =
          (rtlFraction * letterCount).floor().clamp(0, letterCount - 1);
      final int clusterIdx = arabicIndices[arabicPos];
      final latestClusters = splitIntoClusters(current);
      if (clusterIdx < latestClusters.length &&
          latestClusters[clusterIdx].marks.isEmpty) {
        current = applyHarakatAtCluster(current, clusterIdx, det.mark).text;
      }
    }
    return current;
  }

  static String? _classifyAboveStroke(_StrokeBox s, double bodyHeight) {
    if (s.horizontalReversals >= 2) {
      return shadda;
    }
    if (s.isClosedLoop && s.width <= math.max(20.0, bodyHeight * 0.25)) {
      return s.pathLength > (s.width + s.height) * 1.45 ? damma : sukun;
    }
    if (s.hasDownTail || (s.height > s.width * 0.85 && s.horizontalReversals == 1)) {
      return damma;
    }
    if (s.isSlantedDash || s.width >= math.max(13.0, bodyHeight * 0.16)) {
      return fatha;
    }
    return null;
  }

  static String? _classifySoloDiacriticStrokes(List<List<Offset>> strokes) {
    if (strokes.isEmpty) return null;
    if (strokes.length == 2) {
      final a = _StrokeBox.fromPoints(strokes[0]);
      final b = _StrokeBox.fromPoints(strokes[1]);
      if (a.isSlantedDash &&
          b.isSlantedDash &&
          (a.centerX - b.centerX).abs() <= math.max(24.0, a.width)) {
        return fathatan;
      }
      return null;
    }
    final s = _StrokeBox.fromPoints(strokes.first);
    if (s.width > 95.0 || s.height > 95.0) return null;
    if (s.horizontalReversals >= 2) return shadda;
    if (s.isClosedLoop && s.pathLength <= 110.0) {
      return s.hasDownTail ? damma : sukun;
    }
    if (s.isSlantedDash && s.width >= 14.0) {
      return fatha;
    }
    return null;
  }
}

class _DetectedDiacritic {
  final double centerX;
  final String mark;

  const _DetectedDiacritic({
    required this.centerX,
    required this.mark,
  });
}

class _StrokeBox {
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
  final double pathLength;
  final int horizontalReversals;
  final bool isClosedLoop;
  final bool hasDownTail;
  final bool isSlantedDash;

  const _StrokeBox({
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.pathLength,
    required this.horizontalReversals,
    required this.isClosedLoop,
    required this.hasDownTail,
    required this.isSlantedDash,
  });

  double get width => maxX - minX;
  double get height => maxY - minY;
  double get centerX => (minX + maxX) / 2;
  double get centerY => (minY + maxY) / 2;

  factory _StrokeBox.fromPoints(List<Offset> pts) {
    double minX = double.infinity;
    double maxX = -double.infinity;
    double minY = double.infinity;
    double maxY = -double.infinity;
    double len = 0.0;
    int reversals = 0;
    int prevDxSign = 0;

    for (int i = 0; i < pts.length; i++) {
      final p = pts[i];
      if (p.dx < minX) minX = p.dx;
      if (p.dx > maxX) maxX = p.dx;
      if (p.dy < minY) minY = p.dy;
      if (p.dy > maxY) maxY = p.dy;
      if (i > 0) {
        final prev = pts[i - 1];
        len += (p - prev).distance;
        final dx = p.dx - prev.dx;
        if (dx.abs() > 1.5) {
          final sign = dx > 0 ? 1 : -1;
          if (prevDxSign != 0 && sign != prevDxSign) {
            reversals++;
          }
          prevDxSign = sign;
        }
      }
    }

    final double w = math.max(1.0, maxX - minX);
    final double h = math.max(1.0, maxY - minY);
    final double startEndDist =
        pts.length >= 2 ? (pts.first - pts.last).distance : 0.0;
    final bool closedLoop = pts.length >= 5 &&
        startEndDist <= math.max(w, h) * 0.45 &&
        len >= (w + h) * 1.1;
    final bool downTail = pts.length >= 4 &&
        (pts.last.dy - minY) >= h * 0.72 &&
        len >= (w + h) * 1.2;
    final bool slantedDash = reversals == 0 &&
        w >= 11.0 &&
        w >= h * 1.05 &&
        len <= math.sqrt(w * w + h * h) * 1.55;

    return _StrokeBox(
      minX: minX,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
      pathLength: len,
      horizontalReversals: reversals,
      isClosedLoop: closedLoop,
      hasDownTail: downTail,
      isSlantedDash: slantedDash,
    );
  }
}
