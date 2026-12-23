import 'package:flutter/material.dart';

import '../core/l10n/app_strings.dart';

/// All 7 classroom formats + saved Whiteboard notes supported by the AnyFile Hub.
enum MediaKind { pdf, video, audio, image, excel, word, ppt, whiteboard }

enum SaveTargetMode { overwriteOriginal, saveDuplicate, cancel }

class MediaSaveResult {
  final bool saved;
  final bool overwritten;
  final bool fallbackDuplicate;
  final String path;
  final String displayName;
  final String folder;

  const MediaSaveResult({
    required this.saved,
    this.overwritten = false,
    this.fallbackDuplicate = false,
    this.path = '',
    this.displayName = '',
    this.folder = 'Download/Ibadia',
  });

  static const MediaSaveResult failed = MediaSaveResult(saved: false);

  factory MediaSaveResult.fromMap(Map<dynamic, dynamic> map) {
    return MediaSaveResult(
      saved: (map['saved'] as bool?) ?? false,
      overwritten: (map['overwritten'] as bool?) ?? false,
      fallbackDuplicate: (map['fallbackDuplicate'] as bool?) ?? false,
      path: (map['path'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? '',
      folder: (map['folder'] as String?) ?? 'Download/Ibadia',
    );
  }
}

class MediaFormatMeta {
  const MediaFormatMeta._();

  static const List<MediaKind> allKinds = [
    MediaKind.pdf,
    MediaKind.video,
    MediaKind.audio,
    MediaKind.image,
    MediaKind.excel,
    MediaKind.word,
    MediaKind.ppt,
    MediaKind.whiteboard,
  ];

  static const Set<String> pdfExts = {'pdf'};
  static const Set<String> videoExts = {
    'mp4', 'mkv', 'webm', 'mov', 'avi', '3gp', 'm4v', 'ts', 'flv', 'wmv', 'mpeg', 'mpg',
  };
  static const Set<String> audioExts = {
    'mp3', 'm4a', 'wav', 'ogg', 'opus', 'aac', 'flac', 'amr', 'wma',
  };
  static const Set<String> imageExts = {
    'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'heif', 'tif', 'tiff',
  };
  static const Set<String> excelExts = {'xlsx', 'xls', 'csv', 'ods'};
  static const Set<String> wordExts = {'docx', 'doc', 'rtf', 'txt', 'md', 'json', 'odt'};
  static const Set<String> pptExts = {'pptx', 'ppt', 'odp'};

  static String extractExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot >= 0 && dot + 1 < name.length) {
      return name.substring(dot + 1).toLowerCase().trim();
    }
    return '';
  }

  static MediaKind classify({
    String kindRaw = '',
    String name = '',
    String mimeType = '',
  }) {
    final k = kindRaw.toLowerCase();
    if (k == 'pdf') return MediaKind.pdf;
    if (k == 'video') return MediaKind.video;
    if (k == 'audio') return MediaKind.audio;
    if (k == 'image') return MediaKind.image;
    if (k == 'excel') return MediaKind.excel;
    if (k == 'word') return MediaKind.word;
    if (k == 'ppt') return MediaKind.ppt;
    if (k == 'whiteboard') return MediaKind.whiteboard;

    final ext = extractExtension(name);
    final m = mimeType.toLowerCase();
    if (pdfExts.contains(ext) || m == 'application/pdf') return MediaKind.pdf;
    if (videoExts.contains(ext) || m.startsWith('video/')) return MediaKind.video;
    if (audioExts.contains(ext) || m.startsWith('audio/')) return MediaKind.audio;
    if (imageExts.contains(ext) || m.startsWith('image/')) return MediaKind.image;
    if (excelExts.contains(ext) || m.contains('spreadsheet') || m.contains('excel') || m == 'text/csv') {
      return MediaKind.excel;
    }
    if (pptExts.contains(ext) || m.contains('presentation') || m.contains('powerpoint')) {
      return MediaKind.ppt;
    }
    return MediaKind.word;
  }

  static String defaultMimeType(String name, MediaKind kind) {
    switch (extractExtension(name)) {
      case 'pdf':
        return 'application/pdf';
      case 'mp4':
        return 'video/mp4';
      case 'mkv':
        return 'video/x-matroska';
      case 'webm':
        return 'video/webm';
      case 'mov':
        return 'video/quicktime';
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
        return 'audio/mp4';
      case 'wav':
        return 'audio/wav';
      case 'ogg':
      case 'opus':
        return 'audio/ogg';
      case 'aac':
        return 'audio/aac';
      case 'flac':
        return 'audio/flac';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'bmp':
        return 'image/bmp';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'csv':
        return 'text/csv';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'doc':
        return 'application/msword';
      case 'rtf':
        return 'application/rtf';
      case 'txt':
        return 'text/plain';
      case 'md':
        return 'text/markdown';
      case 'json':
        return 'application/json';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      default:
        switch (kind) {
          case MediaKind.pdf:
            return 'application/pdf';
          case MediaKind.video:
            return 'video/*';
          case MediaKind.audio:
            return 'audio/*';
          case MediaKind.image:
            return 'image/*';
          case MediaKind.excel:
            return 'text/csv';
          case MediaKind.word:
            return 'text/plain';
          case MediaKind.ppt:
            return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
          case MediaKind.whiteboard:
            return 'application/pdf';
        }
    }
  }

  static IconData icon(MediaKind kind) {
    switch (kind) {
      case MediaKind.pdf:
        return Icons.picture_as_pdf_rounded;
      case MediaKind.video:
        return Icons.smart_display_rounded;
      case MediaKind.audio:
        return Icons.audiotrack_rounded;
      case MediaKind.image:
        return Icons.image_rounded;
      case MediaKind.excel:
        return Icons.table_chart_rounded;
      case MediaKind.word:
        return Icons.description_rounded;
      case MediaKind.ppt:
        return Icons.slideshow_rounded;
      case MediaKind.whiteboard:
        return Icons.draw_rounded;
    }
  }

  static Color accent(MediaKind kind) {
    switch (kind) {
      case MediaKind.pdf:
        return const Color(0xFFDC2626);
      case MediaKind.video:
        return const Color(0xFF0284C7);
      case MediaKind.audio:
        return const Color(0xFF7C3AED);
      case MediaKind.image:
        return const Color(0xFF059669);
      case MediaKind.excel:
        return const Color(0xFF15803D);
      case MediaKind.word:
        return const Color(0xFF1D4ED8);
      case MediaKind.ppt:
        return const Color(0xFFEA580C);
      case MediaKind.whiteboard:
        return const Color(0xFF0F766E);
    }
  }

  static String label(MediaKind kind, AppStrings t) {
    switch (kind) {
      case MediaKind.pdf:
        return t.anyFileKindPdf;
      case MediaKind.video:
        return t.anyFileKindVideo;
      case MediaKind.audio:
        return t.anyFileKindAudio;
      case MediaKind.image:
        return t.anyFileKindImage;
      case MediaKind.excel:
        return t.anyFileKindExcel;
      case MediaKind.word:
        return t.anyFileKindWord;
      case MediaKind.ppt:
        return t.anyFileKindPpt;
      case MediaKind.whiteboard:
        return t.anyFileKindWhiteboard;
    }
  }

  static bool isLegacyBinaryOffice(String extension) {
    final e = extension.toLowerCase();
    return e == 'doc' || e == 'xls' || e == 'ppt' || e == 'odt' || e == 'ods' || e == 'odp';
  }
}

class StoragePermissionInfo {
  final bool granted;
  final bool needsAllFilesAccess;
  final int sdkInt;

  const StoragePermissionInfo({
    required this.granted,
    required this.needsAllFilesAccess,
    required this.sdkInt,
  });

  static const StoragePermissionInfo unsupported = StoragePermissionInfo(
    granted: false,
    needsAllFilesAccess: false,
    sdkInt: 0,
  );
}

class MediaLibraryItem {
  final String id;
  final String name;
  final String path;
  final String contentUri;
  final String mimeType;
  final String extension;
  final int sizeBytes;
  final int dateModifiedMs;
  final int durationMs;
  final MediaKind kind;
  final bool isInIbadiaDownloads;
  final String? whiteboardNoteId; // Populated for MediaKind.whiteboard entries
  final List<int>? webBytes; // Populated only for manually imported files on Web

  const MediaLibraryItem({
    required this.id,
    required this.name,
    required this.path,
    required this.contentUri,
    required this.mimeType,
    this.extension = '',
    required this.sizeBytes,
    required this.dateModifiedMs,
    required this.durationMs,
    required this.kind,
    this.isInIbadiaDownloads = false,
    this.whiteboardNoteId,
    this.webBytes,
  });

  String get effectiveExtension =>
      extension.isNotEmpty ? extension.toLowerCase() : MediaFormatMeta.extractExtension(name);

  bool get isPdf => kind == MediaKind.pdf;
  bool get isVideo => kind == MediaKind.video;
  bool get isAudio => kind == MediaKind.audio;
  bool get isImage => kind == MediaKind.image;
  bool get isExcel => kind == MediaKind.excel;
  bool get isWord => kind == MediaKind.word;
  bool get isPpt => kind == MediaKind.ppt;
  bool get isWhiteboard => kind == MediaKind.whiteboard;

  String get stableKey {
    if (whiteboardNoteId != null && whiteboardNoteId!.isNotEmpty) {
      return 'wb:$whiteboardNoteId';
    }
    if (path.isNotEmpty) return path;
    if (contentUri.isNotEmpty) return contentUri;
    return id;
  }

  factory MediaLibraryItem.fromPlatformMap(Map<dynamic, dynamic> map) {
    final kindRaw = (map['kind'] as String?) ?? '';
    final mime = (map['mimeType'] as String?) ?? '';
    final name = (map['name'] as String?) ?? 'File';
    final path = (map['path'] as String?) ?? '';
    final kind = MediaFormatMeta.classify(
      kindRaw: kindRaw,
      name: name,
      mimeType: mime,
    );
    final ext = ((map['extension'] as String?) ?? '').isNotEmpty
        ? (map['extension'] as String).toLowerCase()
        : MediaFormatMeta.extractExtension(name);
    final normPath = path.replaceAll('\\', '/').toLowerCase();
    final isIbadia = (map['isInIbadiaDownloads'] as bool?) ??
        normPath.contains('/download/ibadia/');
    return MediaLibraryItem(
      id: (map['id'] as String?) ?? name,
      name: name,
      path: path,
      contentUri: (map['contentUri'] as String?) ?? '',
      mimeType: mime.isNotEmpty
          ? mime
          : MediaFormatMeta.defaultMimeType(name, kind),
      extension: ext,
      sizeBytes: ((map['sizeBytes'] as num?) ?? 0).toInt(),
      dateModifiedMs: ((map['dateModifiedMs'] as num?) ?? 0).toInt(),
      durationMs: ((map['durationMs'] as num?) ?? 0).toInt(),
      kind: kind,
      isInIbadiaDownloads: isIbadia,
    );
  }

  String get formattedSize {
    if (sizeBytes <= 0) return '—';
    const units = ['B', 'KB', 'MB', 'GB'];
    double v = sizeBytes.toDouble();
    int i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return i == 0 ? '${v.round()} ${units[i]}' : '${v.toStringAsFixed(1)} ${units[i]}';
  }

  String get formattedDuration {
    if (durationMs <= 0) return '';
    final totalSec = durationMs ~/ 1000;
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  /// Base file name without trailing extension (e.g. `Notes` for `Notes.pdf`).
  String get baseName {
    if (isWhiteboard) return name;
    final dot = name.lastIndexOf('.');
    if (dot > 0) return name.substring(0, dot);
    return name;
  }

  /// Locked extension with leading dot (e.g. `.pdf`), or empty if none.
  String get extensionWithDot {
    if (isWhiteboard) return '';
    final dot = name.lastIndexOf('.');
    if (dot > 0 && dot + 1 < name.length) {
      return name.substring(dot);
    }
    return extension.isNotEmpty ? '.$extension' : '';
  }

  /// Readable parent folder location relative to device storage root.
  String get folderLabel {
    if (isWhiteboard) return 'Whiteboard';
    if (path.isEmpty) {
      return contentUri.isNotEmpty ? 'Device Storage' : 'Imported';
    }
    final norm = path.replaceAll('\\', '/');
    final slash = norm.lastIndexOf('/');
    if (slash <= 0) return 'Internal Storage';
    var dir = norm.substring(0, slash);
    const prefixes = [
      '/storage/emulated/0/',
      '/storage/self/primary/',
      '/sdcard/',
    ];
    for (final p in prefixes) {
      if (dir.toLowerCase().startsWith(p)) {
        dir = dir.substring(p.length);
        break;
      }
    }
    if (dir == '/storage/emulated/0' || dir.isEmpty) {
      return 'Internal Storage';
    }
    // Keep readable tail when paths are very deep.
    final parts = dir.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length > 3) {
      return '.../${parts.sublist(parts.length - 3).join('/')}';
    }
    return parts.join('/');
  }

  /// Short immediate parent folder name for category filter chips.
  String get immediateFolderName {
    if (isWhiteboard) return 'Whiteboard';
    if (isInIbadiaDownloads) return 'Ibadia';
    if (path.isEmpty) return '';
    final norm = path.replaceAll('\\', '/');
    final parts = norm.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length < 2) return '';
    return parts[parts.length - 2];
  }

  MediaLibraryItem copyWith({
    String? id,
    String? name,
    String? path,
    String? contentUri,
    String? mimeType,
    String? extension,
    int? sizeBytes,
    int? dateModifiedMs,
    int? durationMs,
    MediaKind? kind,
    bool? isInIbadiaDownloads,
  }) {
    return MediaLibraryItem(
      id: id ?? this.id,
      name: name ?? this.name,
      path: path ?? this.path,
      contentUri: contentUri ?? this.contentUri,
      mimeType: mimeType ?? this.mimeType,
      extension: extension ?? this.extension,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      dateModifiedMs: dateModifiedMs ?? this.dateModifiedMs,
      durationMs: durationMs ?? this.durationMs,
      kind: kind ?? this.kind,
      isInIbadiaDownloads: isInIbadiaDownloads ?? this.isInIbadiaDownloads,
      whiteboardNoteId: whiteboardNoteId,
      webBytes: webBytes,
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'id': id,
        'name': name,
        'path': path,
        'contentUri': contentUri,
        'mimeType': mimeType,
        'extension': extension,
        'sizeBytes': sizeBytes,
        'dateModifiedMs': dateModifiedMs,
        'durationMs': durationMs,
        'kind': kind.name,
        'isInIbadiaDownloads': isInIbadiaDownloads,
      };

  factory MediaLibraryItem.fromCacheJson(Map<String, dynamic> json) {
    return MediaLibraryItem.fromPlatformMap(json);
  }
}

class MediaFolder {
  final String id;
  final String name;
  final String? parentId; // null => top-level folder inside My Folders
  final int createdAtMs;
  final int updatedAtMs;

  const MediaFolder({
    required this.id,
    required this.name,
    this.parentId,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (parentId != null && parentId!.isNotEmpty) 'parentId': parentId,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
      };

  factory MediaFolder.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rawParent = json['parentId'] as String?;
    return MediaFolder(
      id: (json['id'] as String?) ?? 'fld_$now',
      name: (json['name'] as String?) ?? 'Folder',
      parentId: (rawParent != null && rawParent.isNotEmpty) ? rawParent : null,
      createdAtMs: ((json['createdAtMs'] as num?) ?? now).toInt(),
      updatedAtMs: ((json['updatedAtMs'] as num?) ?? now).toInt(),
    );
  }

  MediaFolder copyWith({
    String? name,
    String? parentId,
    bool clearParent = false,
    int? updatedAtMs,
  }) {
    return MediaFolder(
      id: id,
      name: name ?? this.name,
      parentId: clearParent ? null : (parentId ?? this.parentId),
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }
}

class MediaItemMeta {
  final String? customTitle;
  final bool isStarred;
  final List<String> folderIds;
  final int lastPdfPage;
  final double lastPdfScrollOffset;
  final int lastVideoPositionMs;
  final int lastAudioPositionMs;
  final int updatedAtMs;

  const MediaItemMeta({
    this.customTitle,
    this.isStarred = false,
    this.folderIds = const [],
    this.lastPdfPage = 0,
    this.lastPdfScrollOffset = 0.0,
    this.lastVideoPositionMs = 0,
    this.lastAudioPositionMs = 0,
    this.updatedAtMs = 0,
  });

  Map<String, dynamic> toJson() => {
        if (customTitle != null && customTitle!.trim().isNotEmpty)
          'customTitle': customTitle!.trim(),
        'isStarred': isStarred,
        if (folderIds.isNotEmpty) 'folderIds': folderIds,
        if (lastPdfPage > 0) 'lastPdfPage': lastPdfPage,
        if (lastPdfScrollOffset > 0.5)
          'lastPdfScrollOffset': lastPdfScrollOffset,
        if (lastVideoPositionMs > 0) 'lastVideoPositionMs': lastVideoPositionMs,
        if (lastAudioPositionMs > 0) 'lastAudioPositionMs': lastAudioPositionMs,
        'updatedAtMs': updatedAtMs,
      };

  factory MediaItemMeta.fromJson(Map<String, dynamic> json) {
    final rawFolders = (json['folderIds'] as List<dynamic>?) ?? const [];
    return MediaItemMeta(
      customTitle: json['customTitle'] as String?,
      isStarred: (json['isStarred'] as bool?) ?? false,
      folderIds: rawFolders.whereType<String>().toList(),
      lastPdfPage: ((json['lastPdfPage'] as num?) ?? 0).toInt(),
      lastPdfScrollOffset:
          ((json['lastPdfScrollOffset'] as num?) ?? 0.0).toDouble(),
      lastVideoPositionMs: ((json['lastVideoPositionMs'] as num?) ?? 0).toInt(),
      lastAudioPositionMs: ((json['lastAudioPositionMs'] as num?) ?? 0).toInt(),
      updatedAtMs: ((json['updatedAtMs'] as num?) ?? 0).toInt(),
    );
  }

  MediaItemMeta copyWith({
    String? customTitle,
    bool clearCustomTitle = false,
    bool? isStarred,
    List<String>? folderIds,
    int? lastPdfPage,
    double? lastPdfScrollOffset,
    int? lastVideoPositionMs,
    int? lastAudioPositionMs,
    int? updatedAtMs,
  }) {
    return MediaItemMeta(
      customTitle:
          clearCustomTitle ? null : (customTitle ?? this.customTitle),
      isStarred: isStarred ?? this.isStarred,
      folderIds: folderIds ?? this.folderIds,
      lastPdfPage: lastPdfPage ?? this.lastPdfPage,
      lastPdfScrollOffset: lastPdfScrollOffset ?? this.lastPdfScrollOffset,
      lastVideoPositionMs: lastVideoPositionMs ?? this.lastVideoPositionMs,
      lastAudioPositionMs: lastAudioPositionMs ?? this.lastAudioPositionMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }
}

enum PdfInkTool { pen, highlighter }

class PdfPageStroke {
  final PdfInkTool tool;
  final int colorValue;
  final double widthNorm; // fraction of page width
  final List<List<double>> points; // normalized [x, y] in 0..1
  final String? name;
  final bool hidden;

  const PdfPageStroke({
    required this.tool,
    required this.colorValue,
    required this.widthNorm,
    required this.points,
    this.name,
    this.hidden = false,
  });

  PdfPageStroke copyWith({
    PdfInkTool? tool,
    int? colorValue,
    double? widthNorm,
    List<List<double>>? points,
    String? name,
    bool? hidden,
  }) {
    return PdfPageStroke(
      tool: tool ?? this.tool,
      colorValue: colorValue ?? this.colorValue,
      widthNorm: widthNorm ?? this.widthNorm,
      points: points ?? this.points,
      name: name ?? this.name,
      hidden: hidden ?? this.hidden,
    );
  }

  Map<String, dynamic> toJson() => {
        'tool': tool.name,
        'colorValue': colorValue,
        'widthNorm': widthNorm,
        'points': points,
        if (name != null && name!.isNotEmpty) 'name': name,
        if (hidden) 'hidden': true,
      };

  Map<String, dynamic> toNativeJson() => {
        'hl': tool == PdfInkTool.highlighter,
        'color': colorValue,
        'w': widthNorm,
        'pts': points,
      };

  factory PdfPageStroke.fromJson(Map<String, dynamic> json) {
    final rawPts = (json['points'] as List<dynamic>?) ?? const [];
    final pts = <List<double>>[];
    for (final p in rawPts) {
      if (p is List && p.length >= 2) {
        pts.add([
          ((p[0] as num?) ?? 0).toDouble().clamp(0.0, 1.0),
          ((p[1] as num?) ?? 0).toDouble().clamp(0.0, 1.0),
        ]);
      }
    }
    return PdfPageStroke(
      tool: (json['tool'] as String?) == 'highlighter'
          ? PdfInkTool.highlighter
          : PdfInkTool.pen,
      colorValue: ((json['colorValue'] as num?) ?? 0xFFEF4444).toInt(),
      widthNorm:
          ((json['widthNorm'] as num?) ?? 0.006).toDouble().clamp(0.001, 0.08),
      points: pts,
      name: json['name'] as String?,
      hidden: (json['hidden'] as bool?) ?? false,
    );
  }
}

class PdfDocHandle {
  final String docId;
  final int pageCount;
  final double firstPageWidth;
  final double firstPageHeight;

  const PdfDocHandle({
    required this.docId,
    required this.pageCount,
    required this.firstPageWidth,
    required this.firstPageHeight,
  });
}

class PdfPageSize {
  final double width;
  final double height;

  const PdfPageSize({required this.width, required this.height});

  double get aspectRatio => height > 0 ? (width / height).clamp(0.25, 4.0) : 0.707;
}

class PdfSearchHit {
  final int pageIndex;
  final String snippet;
  final int matchCount;
  final double? focusY;
  final String source;
  final List<Rect> rects;

  const PdfSearchHit({
    required this.pageIndex,
    required this.snippet,
    this.matchCount = 1,
    this.focusY,
    this.source = 'offline',
    this.rects = const [],
  });

  factory PdfSearchHit.fromMap(Map<dynamic, dynamic> map) {
    final rawRects = map['rects'];
    final rects = <Rect>[];
    if (rawRects is List) {
      for (final r in rawRects) {
        if (r is Map) {
          final l = ((r['l'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
          final t = ((r['t'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
          final ri = ((r['r'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
          final b = ((r['b'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
          if (ri > l && b > t) {
            rects.add(Rect.fromLTRB(l, t, ri, b));
          }
        }
      }
    }
    final rawFocusY = map['focusY'];
    return PdfSearchHit(
      pageIndex: ((map['pageIndex'] as num?) ?? 0).toInt(),
      snippet: (map['snippet'] as String?) ?? '',
      matchCount: ((map['matchCount'] as num?) ?? 1).toInt(),
      focusY: rawFocusY is num ? rawFocusY.toDouble().clamp(0.0, 1.0) : null,
      source: (map['source'] as String?) ?? 'offline',
      rects: rects,
    );
  }
}

class PdfOcrWord {
  final String text;
  final Rect rect;

  const PdfOcrWord({required this.text, required this.rect});

  factory PdfOcrWord.fromMap(Map<dynamic, dynamic> map) {
    final l = ((map['l'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
    final t = ((map['t'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
    final r = ((map['r'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
    final b = ((map['b'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
    return PdfOcrWord(
      text: (map['text'] as String?) ?? '',
      rect: Rect.fromLTRB(l, t, r < l ? l : r, b < t ? t : b),
    );
  }
}

class PdfOcrLine {
  final String text;
  final Rect rect;
  final List<PdfOcrWord> words;

  const PdfOcrLine({
    required this.text,
    required this.rect,
    this.words = const [],
  });

  factory PdfOcrLine.fromMap(Map<dynamic, dynamic> map) {
    final l = ((map['l'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
    final t = ((map['t'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
    final r = ((map['r'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
    final b = ((map['b'] as num?) ?? 0).toDouble().clamp(0.0, 1.0);
    final rawWords = map['words'];
    final words = rawWords is List
        ? rawWords.whereType<Map>().map(PdfOcrWord.fromMap).toList()
        : const <PdfOcrWord>[];
    return PdfOcrLine(
      text: (map['text'] as String?) ?? '',
      rect: Rect.fromLTRB(l, t, r < l ? l : r, b < t ? t : b),
      words: words,
    );
  }
}

class PdfOcrPageResult {
  final int pageIndex;
  final String text;
  final List<PdfOcrLine> lines;

  const PdfOcrPageResult({
    required this.pageIndex,
    required this.text,
    this.lines = const [],
  });

  factory PdfOcrPageResult.fromMap(Map<dynamic, dynamic> map) {
    final rawLines = map['lines'];
    final lines = rawLines is List
        ? rawLines.whereType<Map>().map(PdfOcrLine.fromMap).toList()
        : const <PdfOcrLine>[];
    return PdfOcrPageResult(
      pageIndex: ((map['pageIndex'] as num?) ?? 0).toInt(),
      text: (map['text'] as String?) ?? '',
      lines: lines,
    );
  }
}

class MediaRenameResult {
  final bool renamed;
  final bool fallbackMetaOnly;
  final String newPath;
  final String newName;
  final String contentUri;
  final String error;

  const MediaRenameResult({
    required this.renamed,
    this.fallbackMetaOnly = false,
    this.newPath = '',
    this.newName = '',
    this.contentUri = '',
    this.error = '',
  });

  static const MediaRenameResult failed = MediaRenameResult(renamed: false);

  factory MediaRenameResult.fromMap(Map<dynamic, dynamic> map) {
    return MediaRenameResult(
      renamed: (map['renamed'] as bool?) ?? false,
      fallbackMetaOnly: (map['fallbackMetaOnly'] as bool?) ?? false,
      newPath: (map['newPath'] as String?) ?? '',
      newName: (map['newName'] as String?) ?? '',
      contentUri: (map['contentUri'] as String?) ?? '',
      error: (map['error'] as String?) ?? '',
    );
  }
}

class TrashMediaItem {
  final String id;
  final String originalName;
  final String originalPath;
  final String trashPath;
  final String mimeType;
  final String extension;
  final MediaKind kind;
  final int sizeBytes;
  final int deletedAtMs;
  final MediaItemMeta? metaSnapshot;

  const TrashMediaItem({
    required this.id,
    required this.originalName,
    required this.originalPath,
    required this.trashPath,
    required this.mimeType,
    required this.extension,
    required this.kind,
    required this.sizeBytes,
    required this.deletedAtMs,
    this.metaSnapshot,
  });

  String get originalFolderLabel {
    final norm = originalPath.replaceAll('\\', '/');
    final slash = norm.lastIndexOf('/');
    if (slash <= 0) return 'Internal Storage';
    var dir = norm.substring(0, slash);
    for (final p in const [
      '/storage/emulated/0/',
      '/storage/self/primary/',
      '/sdcard/',
    ]) {
      if (dir.toLowerCase().startsWith(p)) {
        dir = dir.substring(p.length);
        break;
      }
    }
    return dir.isEmpty ? 'Internal Storage' : dir;
  }

  String get formattedSize {
    if (sizeBytes <= 0) return '—';
    const units = ['B', 'KB', 'MB', 'GB'];
    double v = sizeBytes.toDouble();
    int i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return i == 0
        ? '${v.round()} ${units[i]}'
        : '${v.toStringAsFixed(1)} ${units[i]}';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'originalName': originalName,
        'originalPath': originalPath,
        'trashPath': trashPath,
        'mimeType': mimeType,
        'extension': extension,
        'kind': kind.name,
        'sizeBytes': sizeBytes,
        'deletedAtMs': deletedAtMs,
        if (metaSnapshot != null) 'metaSnapshot': metaSnapshot!.toJson(),
      };

  factory TrashMediaItem.fromJson(Map<String, dynamic> json) {
    final rawMeta = json['metaSnapshot'];
    return TrashMediaItem(
      id: (json['id'] as String?) ?? '',
      originalName: (json['originalName'] as String?) ?? 'File',
      originalPath: (json['originalPath'] as String?) ?? '',
      trashPath: (json['trashPath'] as String?) ?? '',
      mimeType: (json['mimeType'] as String?) ?? 'application/octet-stream',
      extension: (json['extension'] as String?) ?? '',
      kind: MediaFormatMeta.classify(
        kindRaw: (json['kind'] as String?) ?? '',
        name: (json['originalName'] as String?) ?? '',
      ),
      sizeBytes: ((json['sizeBytes'] as num?) ?? 0).toInt(),
      deletedAtMs: ((json['deletedAtMs'] as num?) ?? 0).toInt(),
      metaSnapshot: rawMeta is Map
          ? MediaItemMeta.fromJson(Map<String, dynamic>.from(rawMeta))
          : null,
    );
  }
}

enum PdfMaskKind { rect, brush }

enum PdfMaskStyle { solid, veil }

/// Interactive privacy/valuation mask persisted per PDF page in normalized `0..1` coordinates.
/// Teachers can draw rectangle or freehand brush masks and tap the eye icon beside each mask
/// to reveal or hide answers independently during review.
class PdfMaskItem {
  final String id;
  final PdfMaskKind kind;
  final PdfMaskStyle style;
  final int colorValue;
  final bool revealed;

  // Normalized rectangle bounds (used when kind == rect)
  final double left;
  final double top;
  final double right;
  final double bottom;

  // Normalized polyline points (used when kind == brush) & normalized width
  final List<List<double>> points;
  final double widthNorm;

  // Optional user-assigned layer name
  final String? name;

  const PdfMaskItem({
    required this.id,
    required this.kind,
    this.style = PdfMaskStyle.solid,
    this.colorValue = 0xFF1F2937,
    this.revealed = false,
    this.left = 0,
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
    this.points = const [],
    this.widthNorm = 0.055,
    this.name,
  });

  /// Normalized bounding box `[left, top, right, bottom]` for eye-button placement & hit testing.
  Rect get normalizedBounds {
    if (kind == PdfMaskKind.rect) {
      final l = left < right ? left : right;
      final r = left < right ? right : left;
      final t = top < bottom ? top : bottom;
      final b = top < bottom ? bottom : top;
      return Rect.fromLTRB(l, t, r, b);
    }
    if (points.isEmpty) return Rect.zero;
    double minX = 1, minY = 1, maxX = 0, maxY = 0;
    for (final p in points) {
      if (p[0] < minX) minX = p[0];
      if (p[1] < minY) minY = p[1];
      if (p[0] > maxX) maxX = p[0];
      if (p[1] > maxY) maxY = p[1];
    }
    final pad = (widthNorm * 0.5).clamp(0.015, 0.06);
    return Rect.fromLTRB(
      (minX - pad).clamp(0.0, 1.0),
      (minY - pad).clamp(0.0, 1.0),
      (maxX + pad).clamp(0.0, 1.0),
      (maxY + pad).clamp(0.0, 1.0),
    );
  }

  PdfMaskItem copyWith({
    bool? revealed,
    PdfMaskStyle? style,
    int? colorValue,
    double? left,
    double? top,
    double? right,
    double? bottom,
    List<List<double>>? points,
    double? widthNorm,
    String? name,
  }) {
    return PdfMaskItem(
      id: id,
      kind: kind,
      style: style ?? this.style,
      colorValue: colorValue ?? this.colorValue,
      revealed: revealed ?? this.revealed,
      left: left ?? this.left,
      top: top ?? this.top,
      right: right ?? this.right,
      bottom: bottom ?? this.bottom,
      points: points ?? this.points,
      widthNorm: widthNorm ?? this.widthNorm,
      name: name ?? this.name,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'style': style.name,
        'colorValue': colorValue,
        'revealed': revealed,
        if (name != null && name!.isNotEmpty) 'name': name,
        if (kind == PdfMaskKind.rect) ...{
          'l': left,
          't': top,
          'r': right,
          'b': bottom,
        } else ...{
          'pts': points,
          'w': widthNorm,
        },
      };

  Map<String, dynamic> toNativeJson() => {
        'kind': kind.name,
        'style': style.name,
        'color': colorValue,
        'revealed': revealed,
        if (kind == PdfMaskKind.rect) ...{
          'l': normalizedBounds.left,
          't': normalizedBounds.top,
          'r': normalizedBounds.right,
          'b': normalizedBounds.bottom,
        } else ...{
          'pts': points,
          'w': widthNorm,
        },
      };

  factory PdfMaskItem.fromJson(Map<String, dynamic> json) {
    final kind = (json['kind'] as String?) == 'brush'
        ? PdfMaskKind.brush
        : PdfMaskKind.rect;
    final style = (json['style'] as String?) == 'veil'
        ? PdfMaskStyle.veil
        : PdfMaskStyle.solid;
    final rawPts = (json['pts'] as List<dynamic>?) ?? const [];
    final pts = <List<double>>[];
    for (final p in rawPts) {
      if (p is List && p.length >= 2) {
        pts.add([
          ((p[0] as num?) ?? 0).toDouble().clamp(0.0, 1.0),
          ((p[1] as num?) ?? 0).toDouble().clamp(0.0, 1.0),
        ]);
      }
    }
    return PdfMaskItem(
      id: (json['id'] as String?) ??
          'm_${DateTime.now().microsecondsSinceEpoch}',
      kind: kind,
      style: style,
      colorValue: ((json['colorValue'] as num?) ?? 0xFF1F2937).toInt(),
      revealed: (json['revealed'] as bool?) ?? false,
      left: ((json['l'] as num?) ?? 0).toDouble().clamp(0.0, 1.0),
      top: ((json['t'] as num?) ?? 0).toDouble().clamp(0.0, 1.0),
      right: ((json['r'] as num?) ?? 0).toDouble().clamp(0.0, 1.0),
      bottom: ((json['b'] as num?) ?? 0).toDouble().clamp(0.0, 1.0),
      points: pts,
      widthNorm: ((json['w'] as num?) ?? 0.055).toDouble().clamp(0.015, 0.16),
      name: json['name'] as String?,
    );
  }
}

/// Parsed result of a flexible page-range expression such as `1`, `2-5`, `1, 3, 7`, or `1, 3-5, 8`.
class PdfPageSelectionResult {
  final List<int> indices; // sorted, deduplicated 0-based page indices
  final bool isValid;
  final bool isOutOfRange;

  const PdfPageSelectionResult({
    required this.indices,
    required this.isValid,
    this.isOutOfRange = false,
  });
}

/// Parses 1-based page selection expressions (`1`, `2-5`, `1, 3, 7`, `1, 3-5, 8`) into sorted,
/// deduplicated 0-based indices. When [raw] is blank, selects all pages when [totalPages] is known.
PdfPageSelectionResult parsePdfPageSelection(String raw, {int? totalPages}) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) {
    if (totalPages != null && totalPages > 0) {
      return PdfPageSelectionResult(
        indices: List<int>.generate(totalPages, (i) => i),
        isValid: true,
      );
    }
    return const PdfPageSelectionResult(indices: [], isValid: true);
  }

  final parts = cleaned.split(',');
  final chosen = <int>{};
  final rangeRe = RegExp(r'^(\d+)\s*-\s*(\d+)$');
  final singleRe = RegExp(r'^(\d+)$');

  for (final p in parts) {
    final token = p.trim();
    if (token.isEmpty) continue;
    final rm = rangeRe.firstMatch(token);
    if (rm != null) {
      final start = int.tryParse(rm.group(1)!);
      final end = int.tryParse(rm.group(2)!);
      if (start == null || end == null || start < 1 || end < start) {
        return const PdfPageSelectionResult(indices: [], isValid: false);
      }
      if (totalPages != null && totalPages > 0 && end > totalPages) {
        return const PdfPageSelectionResult(
          indices: [],
          isValid: false,
          isOutOfRange: true,
        );
      }
      for (int page = start; page <= end; page++) {
        chosen.add(page - 1);
      }
      continue;
    }

    final sm = singleRe.firstMatch(token);
    if (sm != null) {
      final page = int.tryParse(sm.group(1)!);
      if (page == null || page < 1) {
        return const PdfPageSelectionResult(indices: [], isValid: false);
      }
      if (totalPages != null && totalPages > 0 && page > totalPages) {
        return const PdfPageSelectionResult(
          indices: [],
          isValid: false,
          isOutOfRange: true,
        );
      }
      chosen.add(page - 1);
      continue;
    }

    return const PdfPageSelectionResult(indices: [], isValid: false);
  }

  if (chosen.isEmpty) {
    return const PdfPageSelectionResult(indices: [], isValid: false);
  }
  final sorted = chosen.toList()..sort();
  return PdfPageSelectionResult(indices: sorted, isValid: true);
}

