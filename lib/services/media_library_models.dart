import 'dart:typed_data';

enum MediaKind { pdf, video }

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
  final int sizeBytes;
  final int dateModifiedMs;
  final int durationMs;
  final MediaKind kind;
  final Uint8List? webBytes; // Populated only for manually imported files on Web

  const MediaLibraryItem({
    required this.id,
    required this.name,
    required this.path,
    required this.contentUri,
    required this.mimeType,
    required this.sizeBytes,
    required this.dateModifiedMs,
    required this.durationMs,
    required this.kind,
    this.webBytes,
  });

  bool get isPdf => kind == MediaKind.pdf;
  bool get isVideo => kind == MediaKind.video;

  String get stableKey {
    if (path.isNotEmpty) return path;
    if (contentUri.isNotEmpty) return contentUri;
    return id;
  }

  factory MediaLibraryItem.fromPlatformMap(Map<dynamic, dynamic> map) {
    final kindRaw = (map['kind'] as String?) ?? '';
    final mime = (map['mimeType'] as String?) ?? '';
    final name = (map['name'] as String?) ?? 'File';
    final isPdf = kindRaw == 'pdf' ||
        mime.toLowerCase() == 'application/pdf' ||
        name.toLowerCase().endsWith('.pdf');
    return MediaLibraryItem(
      id: (map['id'] as String?) ?? name,
      name: name,
      path: (map['path'] as String?) ?? '',
      contentUri: (map['contentUri'] as String?) ?? '',
      mimeType: mime.isNotEmpty
          ? mime
          : (isPdf ? 'application/pdf' : 'video/*'),
      sizeBytes: ((map['sizeBytes'] as num?) ?? 0).toInt(),
      dateModifiedMs: ((map['dateModifiedMs'] as num?) ?? 0).toInt(),
      durationMs: ((map['durationMs'] as num?) ?? 0).toInt(),
      kind: isPdf ? MediaKind.pdf : MediaKind.video,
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
}

class MediaFolder {
  final String id;
  final String name;
  final int createdAtMs;
  final int updatedAtMs;

  const MediaFolder({
    required this.id,
    required this.name,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
      };

  factory MediaFolder.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return MediaFolder(
      id: (json['id'] as String?) ?? 'fld_$now',
      name: (json['name'] as String?) ?? 'Folder',
      createdAtMs: ((json['createdAtMs'] as num?) ?? now).toInt(),
      updatedAtMs: ((json['updatedAtMs'] as num?) ?? now).toInt(),
    );
  }

  MediaFolder copyWith({String? name, int? updatedAtMs}) {
    return MediaFolder(
      id: id,
      name: name ?? this.name,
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
  final int lastVideoPositionMs;
  final int updatedAtMs;

  const MediaItemMeta({
    this.customTitle,
    this.isStarred = false,
    this.folderIds = const [],
    this.lastPdfPage = 0,
    this.lastVideoPositionMs = 0,
    this.updatedAtMs = 0,
  });

  Map<String, dynamic> toJson() => {
        if (customTitle != null && customTitle!.trim().isNotEmpty)
          'customTitle': customTitle!.trim(),
        'isStarred': isStarred,
        if (folderIds.isNotEmpty) 'folderIds': folderIds,
        if (lastPdfPage > 0) 'lastPdfPage': lastPdfPage,
        if (lastVideoPositionMs > 0) 'lastVideoPositionMs': lastVideoPositionMs,
        'updatedAtMs': updatedAtMs,
      };

  factory MediaItemMeta.fromJson(Map<String, dynamic> json) {
    final rawFolders = (json['folderIds'] as List<dynamic>?) ?? const [];
    return MediaItemMeta(
      customTitle: json['customTitle'] as String?,
      isStarred: (json['isStarred'] as bool?) ?? false,
      folderIds: rawFolders.whereType<String>().toList(),
      lastPdfPage: ((json['lastPdfPage'] as num?) ?? 0).toInt(),
      lastVideoPositionMs: ((json['lastVideoPositionMs'] as num?) ?? 0).toInt(),
      updatedAtMs: ((json['updatedAtMs'] as num?) ?? 0).toInt(),
    );
  }

  MediaItemMeta copyWith({
    String? customTitle,
    bool clearCustomTitle = false,
    bool? isStarred,
    List<String>? folderIds,
    int? lastPdfPage,
    int? lastVideoPositionMs,
    int? updatedAtMs,
  }) {
    return MediaItemMeta(
      customTitle:
          clearCustomTitle ? null : (customTitle ?? this.customTitle),
      isStarred: isStarred ?? this.isStarred,
      folderIds: folderIds ?? this.folderIds,
      lastPdfPage: lastPdfPage ?? this.lastPdfPage,
      lastVideoPositionMs: lastVideoPositionMs ?? this.lastVideoPositionMs,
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

  const PdfPageStroke({
    required this.tool,
    required this.colorValue,
    required this.widthNorm,
    required this.points,
  });

  Map<String, dynamic> toJson() => {
        'tool': tool.name,
        'colorValue': colorValue,
        'widthNorm': widthNorm,
        'points': points,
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
      widthNorm: ((json['widthNorm'] as num?) ?? 0.006).toDouble().clamp(0.001, 0.08),
      points: pts,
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
