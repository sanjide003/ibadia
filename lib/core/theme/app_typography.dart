import 'dart:math' as math;

import '../../services/storage_service.dart';

/// Centralized optical typography calibration and strictly locked proportional
/// font scaling across the entire application.
///
/// Design principles:
/// 1. Core-body visual parity (`Amiri` vs Malayalam/Latin):
///    In `Amiri`, tall ascenders (`ا ل ط ظ ك`) and diacritics occupy extra
///    vertical em-box headroom, making the core glyph body (`ب م س ن ح`)
///    visually shorter than Malayalam (`Noto Sans Malayalam`) at the same
///    nominal `fontSize`. Multiplying the paired Malayalam/body `fontSize` by
///    [amiriOpticalRatio] (`1.18`) aligns Arabic core letter body height 1:1
///    with Malayalam while keeping tall Alif/Lam and Harakat crisp & unclipped.
/// 2. Zero double-scaling:
///    Every explicit-sized screen/widget wraps its typography subtree in
///    `NoTextScaling` and computes sizes via [unifiedScale], so `tvFontScale`
///    and `translationFontSize` scale Arabic and Malayalam in exact lockstep.
/// 3. Unified Arabic Reading Scale (`A-` / `A+` & Settings sliders):
///    Every primary Arabic reading surface (Quran Reader, Adhkar & Duas, Salah
///    Guide / Niyyah / Mayyith, Tajweed verses & examples, Tasbih, and Asmaul
///    Husna) renders at the exact same unified size ([readingArabicPx],
///    [quranLockedRatio] = `1.50`, i.e. `22.5pt : 15pt`), and all sliders /
///    steppers move both values strictly at this locked ratio.
class AppTypography {
  AppTypography._();

  /// Optical multiplier so inline `Amiri` runs inside Malayalam/Latin prose
  /// match visual letter height cleanly.
  static const double amiriOpticalRatio = 1.18;

  /// Slightly higher multiplier for standalone inline Harakat marks
  /// (`ـَ`, `ـِ`, `ـُ`, `ـً`, `ـٍ`, `ـٌ`, `ـْ`, `ـّ`, `ـٰ`) so diacritics stay sharp.
  static const double amiriHarakatRatio = 1.26;

  /// Unified locked Arabic : Translation ratio (`22.5 / 15.0`) shared across
  /// Quran Reader and all other Arabic reading sections.
  static const double quranLockedRatio = 1.50;

  static const double baselineTranslationFontSize = 15.0;
  static const double baselineArabicFontSize =
      baselineTranslationFontSize * quranLockedRatio; // 22.5
  static const double minTranslationFontSize = 12.0;
  static const double maxTranslationFontSize = 40.0;

  static const double minArabicFontSize = 18.0; // 12.0 * 1.50
  static const double maxArabicFontSize = 60.0; // 40.0 * 1.50

  /// Independent classroom defaults for TV Mode (135% of phone baseline).
  static const double defaultTvTranslationFontSize = 20.25;
  static const double defaultTvArabicFontSize =
      defaultTvTranslationFontSize * quranLockedRatio; // 30.375
  static const double minTvTranslationFontSize = 14.0;
  static const double maxTvTranslationFontSize = 54.0;
  static const double minTvArabicFontSize = 21.0; // 14.0 * 1.50
  static const double maxTvArabicFontSize = 81.0; // 54.0 * 1.50

  /// 7% multiplicative step per `A-` / `A+` press so growth is strictly
  /// proportional at every zoom level.
  static const double stepMultiplier = 1.07;

  static double activeMinTranslationSize(AppSettings settings) =>
      settings.tvModeEnabled ? minTvTranslationFontSize : minTranslationFontSize;

  static double activeMaxTranslationSize(AppSettings settings) =>
      settings.tvModeEnabled ? maxTvTranslationFontSize : maxTranslationFontSize;

  static int activeSliderDivisions(AppSettings settings) =>
      settings.tvModeEnabled ? 80 : 56;

  static double activeTranslationFontSize(AppSettings settings) {
    if (settings.tvModeEnabled) {
      return settings.tvTranslationFontSize
          .clamp(minTvTranslationFontSize, maxTvTranslationFontSize)
          .toDouble();
    }
    return settings.translationFontSize
        .clamp(minTranslationFontSize, maxTranslationFontSize)
        .toDouble();
  }

  static double activeArabicFontSize(AppSettings settings) {
    if (settings.tvModeEnabled) {
      return settings.tvArabicFontSize
          .clamp(minTvArabicFontSize, maxTvArabicFontSize)
          .toDouble();
    }
    return settings.arabicFontSize
        .clamp(minArabicFontSize, maxArabicFontSize)
        .toDouble();
  }

  /// Single unified scale factor derived purely from the active mode's
  /// stored font pair (Normal vs. TV Mode). Must be paired with `NoTextScaling`
  /// on the widget subtree so reading text never double-scales.
  static double unifiedScale(AppSettings settings) {
    final safeTrans = activeTranslationFontSize(settings);
    return (safeTrans / baselineTranslationFontSize).clamp(0.68, 5.9).toDouble();
  }

  /// Scaled pixel size for any body/heading/caption text.
  static double bodyPx(AppSettings settings, double basePx) =>
      basePx * unifiedScale(settings);

  /// Scaled pixel size using a precomputed [scale] (linear, zero floor clamps).
  static double scaled(double basePx, double scale) => basePx * scale;

  /// Unified Arabic reading pixel size shared 1:1 across Quran Reader and
  /// all Arabic reading cards (Adhkar, Salah Guide, Tajweed, Tasbih, Asma).
  static double readingArabicPx(AppSettings settings) =>
      scaled(baselineArabicFontSize, unifiedScale(settings));

  /// Calibrated `Amiri` font size for inline Arabic runs inside mixed prose
  /// whose core letter body aligns with [pairedMalayalamPx].
  static double opticalArabic(double pairedMalayalamPx) =>
      pairedMalayalamPx * amiriOpticalRatio;

  /// Calibrated `Amiri` font size for standalone Harakat marks paired with
  /// [pairedMalayalamPx].
  static double opticalHarakat(double pairedMalayalamPx) =>
      pairedMalayalamPx * amiriHarakatRatio;

  static bool canStepDown(AppSettings settings) =>
      activeTranslationFontSize(settings) >
      activeMinTranslationSize(settings) + 0.05;

  static bool canStepUp(AppSettings settings) =>
      activeTranslationFontSize(settings) <
      activeMaxTranslationSize(settings) - 0.05;

  /// Multiplicatively steps the active mode's Arabic and body/translation fonts
  /// in exact locked proportion without modifying the inactive mode.
  static AppSettings stepProportional(AppSettings current, int delta) {
    if (delta == 0) return current;
    final double factor = delta > 0
        ? math.pow(stepMultiplier, delta).toDouble()
        : (1.0 / math.pow(stepMultiplier, -delta).toDouble());
    if (current.tvModeEnabled) {
      final double nextTrans = (current.tvTranslationFontSize * factor)
          .clamp(minTvTranslationFontSize, maxTvTranslationFontSize)
          .toDouble();
      final double nextArabic = (nextTrans * quranLockedRatio)
          .clamp(minTvArabicFontSize, maxTvArabicFontSize)
          .toDouble();
      return current.copyWith(
        tvTranslationFontSize: nextTrans,
        tvArabicFontSize: nextArabic,
      );
    }
    final double nextTrans = (current.translationFontSize * factor)
        .clamp(minTranslationFontSize, maxTranslationFontSize)
        .toDouble();
    final double nextArabic = (nextTrans * quranLockedRatio)
        .clamp(minArabicFontSize, maxArabicFontSize)
        .toDouble();
    return current.copyWith(
      translationFontSize: nextTrans,
      arabicFontSize: nextArabic,
    );
  }

  /// Updates the active mode's translation font size and adjusts its paired
  /// Arabic size strictly at [quranLockedRatio].
  static AppSettings withLockedTranslationSize(
    AppSettings current,
    double nextTranslationSize,
  ) {
    if (current.tvModeEnabled) {
      final double clampedTrans = nextTranslationSize
          .clamp(minTvTranslationFontSize, maxTvTranslationFontSize)
          .toDouble();
      final double lockedArabic = (clampedTrans * quranLockedRatio)
          .clamp(minTvArabicFontSize, maxTvArabicFontSize)
          .toDouble();
      return current.copyWith(
        tvTranslationFontSize: clampedTrans,
        tvArabicFontSize: lockedArabic,
      );
    }
    final double clampedTrans = nextTranslationSize
        .clamp(minTranslationFontSize, maxTranslationFontSize)
        .toDouble();
    final double lockedArabic = (clampedTrans * quranLockedRatio)
        .clamp(minArabicFontSize, maxArabicFontSize)
        .toDouble();
    return current.copyWith(
      translationFontSize: clampedTrans,
      arabicFontSize: lockedArabic,
    );
  }

  /// Updates the active mode's Arabic font size and adjusts its paired
  /// translation size strictly at `1 / quranLockedRatio`.
  static AppSettings withLockedArabicSize(
    AppSettings current,
    double nextArabicSize,
  ) {
    if (current.tvModeEnabled) {
      final double clampedArabic = nextArabicSize
          .clamp(minTvArabicFontSize, maxTvArabicFontSize)
          .toDouble();
      final double lockedTrans = (clampedArabic / quranLockedRatio)
          .clamp(minTvTranslationFontSize, maxTvTranslationFontSize)
          .toDouble();
      return current.copyWith(
        tvArabicFontSize: clampedArabic,
        tvTranslationFontSize: lockedTrans,
      );
    }
    final double clampedArabic = nextArabicSize
        .clamp(minArabicFontSize, maxArabicFontSize)
        .toDouble();
    final double lockedTrans = (clampedArabic / quranLockedRatio)
        .clamp(minTranslationFontSize, maxTranslationFontSize)
        .toDouble();
    return current.copyWith(
      arabicFontSize: clampedArabic,
      translationFontSize: lockedTrans,
    );
  }
}
