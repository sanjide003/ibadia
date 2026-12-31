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

  /// Full AnyFile editing, Document Scanner (OpenCV), and PDFBox tools are
  /// bundled strictly inside the standalone AnyFile app to keep Ibadia small.
  bool get canEditAnyFile => needsOpenCv && needsPdfBox;

  /// Canonical web PWA URL on the shared Vercel domain.
  String get webUrl {
    final base = AppBranding.webAppUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final root = base.isNotEmpty ? base : 'https://ibadia.vercel.app';
    if (subpath.isEmpty) return '$root/';
    return '$root/$subpath/';
  }

  /// Web PWA URL with optional query parameters (e.g. text/lang handoff).
  String webUrlWithQuery(Map<String, String> query) {
    final base = Uri.parse(webUrl);
    if (query.isEmpty) return base.toString();
    return base.replace(queryParameters: query).toString();
  }

  /// Deep-link URI targeting this module (`ibadia-suite://<module>`).
  String deepLinkUri({Map<String, String> query = const {}}) {
    final host = subpath.isEmpty ? 'home' : subpath;
    final base = Uri(scheme: 'ibadia-suite', host: host);
    if (query.isEmpty) return base.toString();
    return base.replace(queryParameters: query).toString();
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

  /// All 6 apps strictly preserve Ibadia's authentic emerald brand identity.
  static const String _brandHex = '#065F46';
  static const Color _brandEmerald = AppBranding.headerEmerald;

  static const List<AppFlavorSpec> all = [
    AppFlavorSpec(
      flavor: AppFlavor.full,
      id: 'full',
      displayName: 'Ibadia',
      shortName: 'Ibadia',
      subpath: '',
      androidPackageId: 'com.ibadia.ibadia',
      apkFileName: 'Ibadia.apk',
      themeColorHex: _brandHex,
      accentColor: _brandEmerald,
      description:
          'Complete suite with Quran, Prayer Times, Tajweed, lightweight AnyFile viewer (with PDF Mask), Whiteboard, and Arabi-Malayalam.',
      icon: Icons.mosque_rounded,
      needsOpenCv: false,
      needsPdfBox: false,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.quran,
      id: 'quran',
      displayName: 'Quran',
      shortName: 'Quran',
      subpath: 'quran',
      androidPackageId: 'com.ibadia.quran',
      apkFileName: 'Ibadia-Quran.apk',
      themeColorHex: _brandHex,
      accentColor: _brandEmerald,
      description:
          'Lightweight Quran reader with Mushaf & Verse modes, bookmarks, audio, and PDF/PNG export.',
      icon: Icons.menu_book_rounded,
      needsOpenCv: false,
      needsPdfBox: false,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.tajweed,
      id: 'tajweed',
      displayName: 'Tajweed',
      shortName: 'Tajweed',
      subpath: 'tajweed',
      androidPackageId: 'com.ibadia.tajweed',
      apkFileName: 'Ibadia-Tajweed.apk',
      themeColorHex: _brandHex,
      accentColor: _brandEmerald,
      description:
          'Tajweed primer, interactive Makharij atlas, and TTQ curriculum with audio guides.',
      icon: Icons.record_voice_over_rounded,
      needsOpenCv: false,
      needsPdfBox: false,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.anyfile,
      id: 'anyfile',
      displayName: 'AnyFile',
      shortName: 'AnyFile',
      subpath: 'anyfile',
      androidPackageId: 'com.ibadia.anyfile',
      apkFileName: 'Ibadia-AnyFile.apk',
      themeColorHex: _brandHex,
      accentColor: _brandEmerald,
      description:
          'Full studio for PDF, Word, Excel, PowerPoint, Image editing, Document Scanner, Audio, and Video.',
      icon: Icons.folder_copy_rounded,
      needsOpenCv: true,
      needsPdfBox: true,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.whiteboard,
      id: 'whiteboard',
      displayName: 'Whiteboard',
      shortName: 'Whiteboard',
      subpath: 'whiteboard',
      androidPackageId: 'com.ibadia.whiteboard',
      apkFileName: 'Ibadia-Whiteboard.apk',
      themeColorHex: _brandHex,
      accentColor: _brandEmerald,
      description:
          'Classroom whiteboard with freehand ink, handwriting input, image editing, and PNG export.',
      icon: Icons.draw_rounded,
      needsOpenCv: false,
      needsPdfBox: false,
    ),
    AppFlavorSpec(
      flavor: AppFlavor.arabiMalayalam,
      id: 'arabi-malayalam',
      displayName: 'Arabi-Malayalam',
      shortName: 'Arabi-Mal',
      subpath: 'arabi-malayalam',
      androidPackageId: 'com.ibadia.arabimalayalam',
      apkFileName: 'Ibadia-ArabiMalayalam.apk',
      themeColorHex: _brandHex,
      accentColor: _brandEmerald,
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

  /// Unified catalog manifest candidate URLs listing per-app APK sizes,
  /// versions, package IDs, and download links.
  static List<String> get catalogManifestCandidateUrls {
    final base = AppBranding.webAppUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final root = base.isNotEmpty ? base : 'https://ibadia.vercel.app';
    return <String>[
      '$root/downloads/versions.json',
      'https://github.com/sanjide003/ibadia/releases/download/latest/versions.json',
    ];
  }

  /// Candidate APK URLs strictly scoped to the currently running flavor.
  static List<String> apkCandidateUrlsForActive([String? manifestApkUrl]) {
    final spec = currentSpec;
    if (spec.isFullSuite) {
      return AppBranding.androidApkCandidateUrls(manifestApkUrl);
    }
    final candidates = <String>[
      if (manifestApkUrl != null && manifestApkUrl.trim().isNotEmpty)
        manifestApkUrl.trim(),
      spec.defaultApkUrl,
    ];
    final unique = <String>[];
    for (final url in candidates) {
      if (!unique.contains(url)) unique.add(url);
    }
    return unique;
  }
}
