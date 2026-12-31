import 'dart:io';

import 'package:flutter/services.dart';

import 'media_library_bridge.dart';
import 'media_library_models.dart';

const MethodChannel _channel = MethodChannel('com.ibadia/media_library');
ExternalMediaHandler? _externalHandler;
MediaLibraryChangedHandler? _mediaChangedHandler;
PipModeChangedHandler? _pipModeChangedHandler;
bool _handlerWired = false;

bool isNativeAutoScanSupportedImpl() => Platform.isAndroid;

void _ensureChannelHandler() {
  if (_handlerWired || !Platform.isAndroid) return;
  _handlerWired = true;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'onExternalFileOpened') {
      final args = call.arguments;
      if (args is Map && _externalHandler != null) {
        _externalHandler!(MediaLibraryItem.fromPlatformMap(args));
      }
    } else if (call.method == 'onMediaLibraryChanged') {
      _mediaChangedHandler?.call();
    } else if (call.method == 'onPipModeChanged') {
      final inPip = call.arguments == true;
      _pipModeChangedHandler?.call(inPip);
    }
  });
}

void setOnExternalFileHandlerImpl(ExternalMediaHandler? handler) {
  _externalHandler = handler;
  _ensureChannelHandler();
}

void setOnMediaChangedHandlerImpl(MediaLibraryChangedHandler? handler) {
  _mediaChangedHandler = handler;
  _ensureChannelHandler();
}

void setOnPipModeChangedHandlerImpl(PipModeChangedHandler? handler) {
  _pipModeChangedHandler = handler;
  _ensureChannelHandler();
}

Future<MediaLibraryItem?> consumeInitialExternalFileImpl() async {
  if (!Platform.isAndroid) return null;
  _ensureChannelHandler();
  try {
    final raw = await _channel.invokeMethod<dynamic>('getInitialExternalFile');
    if (raw is Map) {
      return MediaLibraryItem.fromPlatformMap(raw);
    }
  } catch (_) {}
  return null;
}

Future<StoragePermissionInfo> getStoragePermissionStatusImpl() async {
  if (!Platform.isAndroid) return StoragePermissionInfo.unsupported;
  try {
    final raw =
        await _channel.invokeMethod<dynamic>('getStoragePermissionStatus');
    if (raw is Map) {
      return StoragePermissionInfo(
        granted: (raw['granted'] as bool?) ?? false,
        needsAllFilesAccess: (raw['needsAllFilesAccess'] as bool?) ?? false,
        sdkInt: ((raw['sdkInt'] as num?) ?? 0).toInt(),
      );
    }
  } catch (_) {}
  return StoragePermissionInfo.unsupported;
}

Future<bool> requestAllFilesAccessImpl() async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>('requestAllFilesAccess');
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<List<MediaLibraryItem>> scanAllDeviceMediaImpl() async {
  if (!Platform.isAndroid) return const [];
  try {
    final raw = await _channel.invokeMethod<dynamic>('scanAllDeviceMedia');
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map(MediaLibraryItem.fromPlatformMap)
          .toList();
    }
  } catch (_) {}
  return const [];
}

Future<PdfDocHandle> openPdfDocumentImpl({
  String? filePath,
  String? contentUri,
  Uint8List? webBytes,
  String? password,
}) async {
  if (!Platform.isAndroid) {
    throw UnsupportedError('Native PDF rendering is available on Android/Web.');
  }
  try {
    final raw = await _channel.invokeMethod<dynamic>('openPdfDocument', {
      'filePath': filePath,
      'contentUri': contentUri,
      if (password != null && password.isNotEmpty) 'password': password,
    });
    if (raw is! Map) {
      throw StateError('Invalid response opening PDF');
    }
    return PdfDocHandle(
      docId: (raw['docId'] as String?) ?? '',
      pageCount: ((raw['pageCount'] as num?) ?? 0).toInt(),
      firstPageWidth: ((raw['firstPageWidth'] as num?) ?? 595).toDouble(),
      firstPageHeight: ((raw['firstPageHeight'] as num?) ?? 842).toDouble(),
      isEncrypted: (raw['isEncrypted'] as bool?) ?? false,
    );
  } on PlatformException catch (e) {
    if (e.code == 'PDF_PASSWORD_REQUIRED' ||
        e.code == 'PDF_INVALID_PASSWORD' ||
        (e.message ?? '').toLowerCase().contains('password')) {
      throw PdfAuthException(
        e.code == 'PDF_INVALID_PASSWORD'
            ? 'PDF_INVALID_PASSWORD'
            : 'PDF_PASSWORD_REQUIRED',
        e.message ?? 'Password required',
      );
    }
    rethrow;
  }
}

Future<PdfPageSize> getPdfPageSizeImpl(String docId, int pageIndex) async {
  final raw = await _channel.invokeMethod<dynamic>('getPdfPageSize', {
    'docId': docId,
    'pageIndex': pageIndex,
  });
  if (raw is Map) {
    return PdfPageSize(
      width: ((raw['width'] as num?) ?? 595).toDouble(),
      height: ((raw['height'] as num?) ?? 842).toDouble(),
    );
  }
  return const PdfPageSize(width: 595, height: 842);
}

Future<Uint8List?> renderPdfPagePngImpl(
  String docId,
  int pageIndex, {
  int widthPx = 1080,
}) async {
  if (!Platform.isAndroid) return null;
  try {
    final bytes = await _channel.invokeMethod<Uint8List>('renderPdfPage', {
      'docId': docId,
      'pageIndex': pageIndex,
      'widthPx': widthPx,
    });
    return bytes;
  } catch (_) {
    return null;
  }
}

Future<void> closePdfDocumentImpl(String docId) async {
  if (!Platform.isAndroid || docId.isEmpty) return;
  try {
    await _channel.invokeMethod<bool>('closePdfDocument', {'docId': docId});
  } catch (_) {}
}

Future<Uint8List?> getVideoThumbnailImpl(MediaLibraryItem item) async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<Uint8List>('getVideoThumbnail', {
      'filePath': item.path,
      'contentUri': item.contentUri,
      'dateModifiedMs': item.dateModifiedMs,
    });
  } catch (_) {
    return null;
  }
}

String? createWebVideoObjectUrlImpl(Uint8List bytes, String mimeType) => null;

void revokeWebVideoObjectUrlImpl(String? url) {}

bool localFileExistsImpl(String path) {
  if (path.isEmpty) return false;
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

Future<MediaSaveResult> saveFileToIbadiaDownloadsImpl({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
  String? subfolder,
}) async {
  if (!Platform.isAndroid) return MediaSaveResult.failed;
  try {
    final raw = await _channel.invokeMethod<dynamic>(
      'saveFileToIbadiaDownloads',
      {
        'bytes': bytes,
        'fileName': fileName,
        'mimeType': mimeType,
        if (subfolder != null && subfolder.trim().isNotEmpty)
          'subfolder': subfolder.trim(),
      },
    );
    if (raw is Map) {
      return MediaSaveResult.fromMap(raw);
    }
  } catch (_) {}
  return MediaSaveResult.failed;
}

Future<bool> overwriteOriginalFileImpl({
  String? filePath,
  String? contentUri,
  required Uint8List bytes,
}) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>(
      'overwriteOriginalFile',
      {
        'filePath': filePath,
        'contentUri': contentUri,
        'bytes': bytes,
      },
    );
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<Uint8List?> readFileBytesImpl({
  String? filePath,
  String? contentUri,
  int maxBytes = 25 * 1024 * 1024,
}) async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<Uint8List>(
      'readFileBytes',
      {
        'filePath': filePath,
        'contentUri': contentUri,
        'maxBytes': maxBytes,
      },
    );
  } catch (_) {
    return null;
  }
}

Future<bool> openExternalAppImpl({
  String? filePath,
  String? contentUri,
  required String mimeType,
}) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>(
      'openExternalApp',
      {
        'filePath': filePath,
        'contentUri': contentUri,
        'mimeType': mimeType,
      },
    );
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<MediaSaveResult> captureVideoFrameImpl({
  String? filePath,
  String? contentUri,
  required int positionMs,
  required String fileName,
}) async {
  if (!Platform.isAndroid) return MediaSaveResult.failed;
  try {
    final raw = await _channel.invokeMethod<dynamic>(
      'captureVideoFrame',
      {
        'filePath': filePath,
        'contentUri': contentUri,
        'positionMs': positionMs,
        'fileName': fileName,
      },
    );
    if (raw is Map) {
      return MediaSaveResult.fromMap(raw);
    }
  } catch (_) {}
  return MediaSaveResult.failed;
}

Future<MediaSaveResult> saveFlattenedPdfImpl({
  String? filePath,
  String? contentUri,
  required String strokesByPageJson,
  required String outputMode,
  required String fileName,
}) async {
  if (!Platform.isAndroid) return MediaSaveResult.failed;
  try {
    final raw = await _channel.invokeMethod<dynamic>(
      'saveFlattenedPdf',
      {
        'filePath': filePath,
        'contentUri': contentUri,
        'strokesByPageJson': strokesByPageJson,
        'outputMode': outputMode,
        'fileName': fileName,
      },
    );
    if (raw is Map) {
      return MediaSaveResult.fromMap(raw);
    }
  } catch (_) {}
  return MediaSaveResult.failed;
}

Future<double?> getScreenBrightnessImpl() async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<double>('getScreenBrightness');
  } catch (_) {
    return null;
  }
}

Future<void> setScreenBrightnessImpl(double? brightness) async {
  if (!Platform.isAndroid) return;
  try {
    await _channel.invokeMethod<bool>(
      'setScreenBrightness',
      {'brightness': brightness},
    );
  } catch (_) {}
}

Future<double?> getSystemVolumeImpl() async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<double>('getSystemVolume');
  } catch (_) {
    return null;
  }
}

Future<void> setSystemVolumeImpl(double volume) async {
  if (!Platform.isAndroid) return;
  try {
    await _channel.invokeMethod<bool>(
      'setSystemVolume',
      {'volume': volume.clamp(0.0, 1.0)},
    );
  } catch (_) {}
}

Future<List<MediaLibraryItem>> scanMediaSinceImpl(int sinceEpochMs) async {
  if (!Platform.isAndroid) return const [];
  try {
    final raw = await _channel.invokeMethod<dynamic>(
      'scanMediaSince',
      {'sinceMs': sinceEpochMs},
    );
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map(MediaLibraryItem.fromPlatformMap)
          .toList();
    }
  } catch (_) {}
  return const [];
}

Future<Uint8List?> getPdfThumbnailImpl(MediaLibraryItem item) async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<Uint8List>('getPdfThumbnail', {
      'filePath': item.path,
      'contentUri': item.contentUri,
      'dateModifiedMs': item.dateModifiedMs,
    });
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> getImageThumbnailImpl(MediaLibraryItem item) async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<Uint8List>('getImageThumbnail', {
      'filePath': item.path,
      'contentUri': item.contentUri,
      'dateModifiedMs': item.dateModifiedMs,
    });
  } catch (_) {
    return null;
  }
}

Future<Map<String, dynamic>> searchPdfTextImpl({
  String? docId,
  String? filePath,
  String? contentUri,
  required String query,
}) async {
  if (!Platform.isAndroid || query.trim().isEmpty) {
    return {'hasText': false, 'hits': const <PdfSearchHit>[]};
  }
  try {
    final raw = await _channel.invokeMethod<dynamic>('searchPdfText', {
      'docId': docId,
      'filePath': filePath,
      'contentUri': contentUri,
      'query': query.trim(),
    });
    if (raw is Map) {
      final hasText = (raw['hasText'] as bool?) ?? false;
      final rawHits = raw['hits'];
      final hits = rawHits is List
          ? rawHits.whereType<Map>().map(PdfSearchHit.fromMap).toList()
          : const <PdfSearchHit>[];
      return {'hasText': hasText, 'hits': hits};
    }
  } catch (_) {}
  return {'hasText': false, 'hits': const <PdfSearchHit>[]};
}

bool isPdfSecuritySupportedImpl() => Platform.isAndroid;

Future<Map<String, dynamic>> extractPdfPageTextImpl({
  String? docId,
  String? filePath,
  String? contentUri,
  required int pageIndex,
  double yNorm = 0.5,
}) async {
  if (!Platform.isAndroid || pageIndex < 0) {
    return {'hasText': false, 'text': '', 'paragraph': ''};
  }
  try {
    final raw = await _channel.invokeMethod<dynamic>('extractPdfPageText', {
      'docId': docId,
      'filePath': filePath,
      'contentUri': contentUri,
      'pageIndex': pageIndex,
      'yNorm': yNorm,
    });
    if (raw is Map) {
      return {
        'hasText': (raw['hasText'] as bool?) ?? false,
        'text': (raw['text'] as String?) ?? '',
        'paragraph': (raw['paragraph'] as String?) ?? '',
      };
    }
  } catch (_) {}
  return {'hasText': false, 'text': '', 'paragraph': ''};
}

Future<bool> checkPdfEncryptedImpl({
  String? filePath,
  String? contentUri,
}) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>('checkPdfEncrypted', {
      'filePath': filePath,
      'contentUri': contentUri,
    });
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<Map<String, dynamic>> lockPdfDocumentImpl({
  String? filePath,
  String? contentUri,
  required String password,
  required String outputMode,
  required String fileName,
}) async {
  if (!Platform.isAndroid) return {'saved': false, 'error': 'Unsupported platform'};
  try {
    final raw = await _channel.invokeMethod<dynamic>('lockPdfDocument', {
      'filePath': filePath,
      'contentUri': contentUri,
      'password': password,
      'outputMode': outputMode,
      'fileName': fileName,
    });
    if (raw is Map) return Map<String, dynamic>.from(raw);
  } catch (e) {
    return {'saved': false, 'error': e.toString()};
  }
  return {'saved': false};
}

Future<Map<String, dynamic>> removePdfPasswordImpl({
  String? filePath,
  String? contentUri,
  required String currentPassword,
  required String outputMode,
  required String fileName,
}) async {
  if (!Platform.isAndroid) return {'saved': false, 'error': 'Unsupported platform'};
  try {
    final raw = await _channel.invokeMethod<dynamic>('removePdfPassword', {
      'filePath': filePath,
      'contentUri': contentUri,
      'currentPassword': currentPassword,
      'outputMode': outputMode,
      'fileName': fileName,
    });
    if (raw is Map) return Map<String, dynamic>.from(raw);
  } catch (e) {
    return {'saved': false, 'error': e.toString()};
  }
  return {'saved': false};
}

Future<List<String>> renderPdfPagesToPngFilesImpl({
  String? filePath,
  String? contentUri,
  List<int>? pageIndices,
  int widthPx = 2200,
  String baseName = 'page',
}) async {
  if (!Platform.isAndroid) return const [];
  try {
    final raw = await _channel.invokeMethod<dynamic>(
      'renderPdfPagesToPngFiles',
      {
        'filePath': filePath,
        'contentUri': contentUri,
        'pageIndices': pageIndices,
        'widthPx': widthPx,
        'baseName': baseName,
      },
    );
    if (raw is List) {
      return raw.whereType<String>().where((p) => p.isNotEmpty).toList();
    }
  } catch (_) {}
  return const [];
}

Future<String?> exportPdfPagesToFileImpl({
  String? filePath,
  String? contentUri,
  List<int>? pageIndices,
  String strokesByPageJson = '{}',
  String masksByPageJson = '{}',
  bool includeEdits = false,
  String baseName = 'document',
}) async {
  if (!Platform.isAndroid) return null;
  try {
    final path = await _channel.invokeMethod<String>(
      'exportPdfPagesToFile',
      {
        'filePath': filePath,
        'contentUri': contentUri,
        'pageIndices': pageIndices,
        'strokesByPageJson': strokesByPageJson,
        'masksByPageJson': masksByPageJson,
        'includeEdits': includeEdits,
        'baseName': baseName,
      },
    );
    return (path != null && path.isNotEmpty) ? path : null;
  } catch (_) {
    return null;
  }
}

Future<bool> printPdfDocumentImpl({
  String? filePath,
  String? contentUri,
  Uint8List? webBytes,
  String jobName = 'Ibadia PDF',
  String strokesByPageJson = '{}',
  String masksByPageJson = '{}',
  bool includeEdits = false,
}) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>(
      'printPdfDocument',
      {
        'filePath': filePath,
        'contentUri': contentUri,
        'jobName': jobName,
        'strokesByPageJson': strokesByPageJson,
        'masksByPageJson': masksByPageJson,
        'includeEdits': includeEdits,
      },
    );
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<MediaRenameResult> renameDeviceFileImpl({
  String? filePath,
  String? contentUri,
  required String newFullFileName,
}) async {
  if (!Platform.isAndroid) {
    return const MediaRenameResult(renamed: false, fallbackMetaOnly: true);
  }
  try {
    final raw = await _channel.invokeMethod<dynamic>('renameDeviceFile', {
      'filePath': filePath,
      'contentUri': contentUri,
      'newFileName': newFullFileName,
    });
    if (raw is Map) return MediaRenameResult.fromMap(raw);
  } catch (e) {
    return MediaRenameResult(renamed: false, error: e.toString());
  }
  return MediaRenameResult.failed;
}

Future<Map<String, dynamic>> moveFileToTrashImpl({
  String? filePath,
  String? contentUri,
  required String trashId,
  required String originalName,
}) async {
  if (!Platform.isAndroid) return {'ok': false};
  try {
    final raw = await _channel.invokeMethod<dynamic>('moveFileToTrash', {
      'filePath': filePath,
      'contentUri': contentUri,
      'trashId': trashId,
      'originalName': originalName,
    });
    if (raw is Map) return Map<String, dynamic>.from(raw);
  } catch (_) {}
  return {'ok': false};
}

Future<bool> restoreFileFromTrashImpl({
  required String trashPath,
  required String originalPath,
}) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>('restoreFileFromTrash', {
      'trashPath': trashPath,
      'originalPath': originalPath,
    });
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<bool> deleteTrashedFileImpl(String trashPath) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>('deleteTrashedFile', {
      'trashPath': trashPath,
    });
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<bool> isPipSupportedImpl() async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>('isPipSupported');
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<bool> enterPipModeImpl({
  double aspectW = 16,
  double aspectH = 9,
}) async {
  if (!Platform.isAndroid) return false;
  _ensureChannelHandler();
  try {
    final ok = await _channel.invokeMethod<bool>('enterPipMode', {
      'aspectW': aspectW,
      'aspectH': aspectH,
    });
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<bool> startVideoBgAudioImpl({
  String? filePath,
  String? contentUri,
  required String title,
  required int positionMs,
}) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>('startVideoBgAudio', {
      'filePath': filePath,
      'contentUri': contentUri,
      'title': title,
      'positionMs': positionMs,
    });
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<int> stopVideoBgAudioImpl() async {
  if (!Platform.isAndroid) return 0;
  try {
    final raw = await _channel.invokeMethod<dynamic>('stopVideoBgAudio');
    if (raw is Map && raw['positionMs'] is num) {
      return (raw['positionMs'] as num).toInt();
    }
  } catch (_) {}
  return 0;
}

Future<Map<String, dynamic>> getVideoBgAudioStateImpl() async {
  if (!Platform.isAndroid) {
    return {'active': false, 'playing': false, 'positionMs': 0, 'title': ''};
  }
  try {
    final raw = await _channel.invokeMethod<dynamic>('getVideoBgAudioState');
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
  } catch (_) {}
  return {'active': false, 'playing': false, 'positionMs': 0, 'title': ''};
}

Future<Map<String, dynamic>> getSharedSyncStatusImpl() async {
  if (!Platform.isAndroid) {
    return {'supported': false, 'hasAccess': true, 'rootPath': ''};
  }
  try {
    final raw = await _channel.invokeMethod<dynamic>('getSharedSyncStatus');
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
  } catch (_) {}
  return {'supported': true, 'hasAccess': false, 'rootPath': ''};
}

Future<String?> readSharedSyncJsonImpl(String storeName) async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<String>('readSharedSyncJson', {
      'storeName': storeName,
    });
  } catch (_) {
    return null;
  }
}

Future<bool> writeSharedSyncJsonImpl(String storeName, String content) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>('writeSharedSyncJson', {
      'storeName': storeName,
      'content': content,
    });
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

Future<String?> writeSharedWhiteboardMediaImpl({
  required String fileName,
  required Uint8List bytes,
}) async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<String>('writeSharedWhiteboardMedia', {
      'fileName': fileName,
      'bytes': bytes,
    });
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> readSharedWhiteboardMediaImpl(String fileName) async {
  if (!Platform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<Uint8List>('readSharedWhiteboardMedia', {
      'fileName': fileName,
    });
  } catch (_) {
    return null;
  }
}

Future<bool> deleteSharedWhiteboardMediaImpl(String fileName) async {
  if (!Platform.isAndroid) return false;
  try {
    final ok = await _channel.invokeMethod<bool>('deleteSharedWhiteboardMedia', {
      'fileName': fileName,
    });
    return ok ?? false;
  } catch (_) {
    return false;
  }
}
