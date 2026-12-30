import 'package:flutter/material.dart';

import 'app_branding.dart';

/// Identifies each standalone installable Ibadia app built from this codebase.
enum AppFlavor {
  full,
  quran,
  tajweed,
  anyfile,
  whiteboard,
  arabiMalayalam,
}

/// Static metadata describing a single Ibadia flavor (web subpath + Android APK).
class AppFlavorSpec {
  final AppFlavor flavor;
  final String id;
  final String displayName;
  final String shortName;
  final String subpath;
  final String androidPackageId;
  final String apkFileName;
  final String themeColorHex;
  final Color accentColor;
  final String description;
  final IconData icon;
  final bool needsOpenCv;
  final bool needsPdfBox;

  const AppFlavorSpec({
    required this.flavor,
    required this.id,
    required this.displayName,
    required this.shortName,
    required this.subpath,
    required this.androidPackageId,
    required this.apkFileName,
    required this.themeColorHex,
    required this.accentColor,
    required this.description,
    required this.icon,
    required this.needsOpenCv,
    required this.needsPdfBox,
  });

  bool get isFullSuite => flavor == AppFlavor.full;

  /// Canonical web PWA URL on the shared Vercel domain.
  String get webUrl {
    final base = AppBranding.webAppUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final root = base.isNotEmpty ? base : 'https://ibadia.vercel.app';
    if (subpath.isEmpty) return '$root/';
    return '$root/$subpath/';
  }

  /// Default GitHub Release APK download URL.
  String get defaultApkUrl =>
      'https://github.com/sanjide003/ibadia/releases/download/latest/$apkFileName';

  /// Relative base href used when compiling Flutter Web for this flavor.
  String get baseHref => subpath.isEmpty ? '/' : '/$subpath/';
}

class AppFlavorConfig {
  AppFlavorConfig._();

  static const String _envFlavor = String.fromEnvironment(
    'IBADIA_FLAVOR',
    defaultValue: 'full',
  );

  static AppFlavor _active = fromId(_envFlavor);

  static AppFlavor get active => _active;

  static set active(AppFlavor value) {
    _active = value;
  }

  static AppFlavorSpec get currentSpec => specFor(_active);

  static const List<AppFlavorSpec> all = [
    AppFlavorSpec(
      flavor: AppFlavor.full,
      id: 'full',
      displayName: 'Ibadia',
      shortName: 'Ibadia',
      subpath: '',
      androidPackageId: 'com.ibadia.ibadia',
      apkFileName: 'Ibadia.apk',
      themeColorHex: '#065F46',
      accentColor: Color(0xFF065F46),
      description:
          'Complete suite with Quran, Prayer Times, Tajweed, AnyFile, Whiteboard, and Arabi-Malayalam.',
      icon: Icons.mosque_rounded,
      needsOpenCv: true,
      needsPdfBox: true,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.quran,
      id: 'quran',
      displayName: 'Ibadia Quran',
      shortName: 'Quran',
      subpath: 'quran',
      androidPackageId: 'com.ibadia.quran',
      apkFileName: 'Ibadia-Quran.apk',
      themeColorHex: '#047857',
      accentColor: Color(0xFF047857),
      description:
          'Lightweight Quran reader with Mushaf & Verse modes, bookmarks, audio, and PDF/PNG export.',
      icon: Icons.menu_book_rounded,
      needsOpenCv: false,
      needsPdfBox: false,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.tajweed,
      id: 'tajweed',
      displayName: 'Ibadia Tajweed',
      shortName: 'Tajweed',
      subpath: 'tajweed',
      androidPackageId: 'com.ibadia.tajweed',
      apkFileName: 'Ibadia-Tajweed.apk',
      themeColorHex: '#0F766E',
      accentColor: Color(0xFF0F766E),
      description:
          'Tajweed primer, interactive Makharij atlas, and TTQ curriculum with audio guides.',
      icon: Icons.record_voice_over_rounded,
      needsOpenCv: false,
      needsPdfBox: false,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.anyfile,
      id: 'anyfile',
      displayName: 'Ibadia AnyFile',
      shortName: 'AnyFile',
      subpath: 'anyfile',
      androidPackageId: 'com.ibadia.anyfile',
      apkFileName: 'Ibadia-AnyFile.apk',
      themeColorHex: '#1D4ED8',
      accentColor: Color(0xFF1D4ED8),
      description:
          'All-in-one PDF, Word, Excel, PowerPoint, Image, Scanner, Audio, and Video studio.',
      icon: Icons.folder_copy_rounded,
      needsOpenCv: true,
      needsPdfBox: true,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.whiteboard,
      id: 'whiteboard',
      displayName: 'Ibadia Whiteboard',
      shortName: 'Whiteboard',
      subpath: 'whiteboard',
      androidPackageId: 'com.ibadia.whiteboard',
      apkFileName: 'Ibadia-Whiteboard.apk',
      themeColorHex: '#0E7490',
      accentColor: Color(0xFF0E7490),
      description:
          'Classroom whiteboard with freehand ink, handwriting input, image editing, and PNG export.',
      icon: Icons.draw_rounded,
      needsOpenCv: false,
      needsPdfBox: false,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.arabiMalayalam,
      id: 'arabi-malayalam',
      displayName: 'Ibadia Arabi-Malayalam',
      shortName: 'Arabi-Mal',
      subpath: 'arabi-malayalam',
      androidPackageId: 'com.ibadia.arabimalayalam',
      apkFileName: 'Ibadia-ArabiMalayalam.apk',
      themeColorHex: '#B45309',
      accentColor: Color(0xFFB45309),
      description:
          'Arabi-Malayalam converter, custom script studio, and shareable PNG card creator.',
      icon: Icons.translate_rounded,
      needsOpenCv: false,
      needsPdfBox: false,
    ),
  ];

  static AppFlavor fromId(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final spec in all) {
      if (spec.id == normalized || spec.subpath == normalized) {
        return spec.flavor;
      }
    }
    return AppFlavor.full;
  }

  static AppFlavorSpec specFor(AppFlavor flavor) {
    for (final spec in all) {
      if (spec.flavor == flavor) return spec;
    }
    return all.first;
  }

  /// Unified catalog manifest candidate URLs listing APK sizes and download links.
  static List<String> get catalogManifestCandidateUrls {
    final base = AppBranding.webAppUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final root = base.isNotEmpty ? base : 'https://ibadia.vercel.app';
    return <String>[
      '$root/downloads/versions.json',
      'https://github.com/sanjide003/ibadia/releases/download/latest/versions.json',
    ];
  }
}
