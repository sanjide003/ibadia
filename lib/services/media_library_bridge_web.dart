import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:web/web.dart' as web;

import 'media_library_bridge.dart';
import 'media_library_models.dart';

const String _pdfJsScriptUrl =
    'https://cdnjs.cloudflare.com/ajax/libs/pdf.js/3.11.174/pdf.min.js';
const String _pdfJsWorkerUrl =
    'https://cdnjs.cloudflare.com/ajax/libs/pdf.js/3.11.174/pdf.worker.min.js';

final Map<String, JSObject> _openWebPdfs = {};
bool _pdfJsLoaded = false;
int _webDocCounter = 0;

bool isNativeAutoScanSupportedImpl() => false;

void setOnExternalFileHandlerImpl(ExternalMediaHandler? handler) {}

void setOnMediaChangedHandlerImpl(MediaLibraryChangedHandler? handler) {}

void setOnPipModeChangedHandlerImpl(PipModeChangedHandler? handler) {}

Future<MediaLibraryItem?> consumeInitialExternalFileImpl() async => null;

Future<StoragePermissionInfo> getStoragePermissionStatusImpl() async =>
    StoragePermissionInfo.unsupported;

Future<bool> requestAllFilesAccessImpl() async => false;

Future<List<MediaLibraryItem>> scanAllDeviceMediaImpl() async => const [];

Future<void> _ensurePdfJsLoaded() async {
  if (_pdfJsLoaded) return;
  final existing = web.window.getProperty<JSAny?>('pdfjsLib'.toJS);
  if (existing != null) {
    _pdfJsLoaded = true;
    return;
  }
  final completer = Completer<void>();
  final script = web.document.createElement('script') as web.HTMLScriptElement;
  script.src = _pdfJsScriptUrl;
  script.async = true;
  script.onLoad.listen((_) {
    try {
      final lib = web.window.getProperty<JSObject>('pdfjsLib'.toJS);
      final workerOpts = lib.getProperty<JSObject>('GlobalWorkerOptions'.toJS);
      workerOpts.setProperty('workerSrc'.toJS, _pdfJsWorkerUrl.toJS);
      _pdfJsLoaded = true;
      if (!completer.isCompleted) completer.complete();
    } catch (e) {
      if (!completer.isCompleted) completer.completeError(e);
    }
  });
  script.onError.listen((_) {
    if (!completer.isCompleted) {
      completer.completeError(StateError('Could not load PDF renderer script'));
    }
  });
  web.document.head?.appendChild(script);
  await completer.future.timeout(const Duration(seconds: 20));
}

Future<PdfDocHandle> openPdfDocumentImpl({
  String? filePath,
  String? contentUri,
  Uint8List? webBytes,
  String? password,
}) async {
  if (webBytes == null || webBytes.isEmpty) {
    throw StateError('PDF bytes are required on Web.');
  }
  await _ensurePdfJsLoaded();
  final pdfjsLib = web.window.getProperty<JSObject>('pdfjsLib'.toJS);
  final params = JSObject();
  params.setProperty('data'.toJS, webBytes.toJS);
  if (password != null && password.isNotEmpty) {
    params.setProperty('password'.toJS, password.toJS);
  }
  final loadingTask = pdfjsLib.callMethod<JSObject>('getDocument'.toJS, params);
  final promise = loadingTask.getProperty<JSPromise<JSObject>>('promise'.toJS);
  late final JSObject doc;
  try {
    doc = await promise.toDart;
  } catch (e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('password')) {
      final incorrect = msg.contains('incorrect') || (password != null && password.isNotEmpty);
      throw PdfAuthException(
        incorrect ? 'PDF_INVALID_PASSWORD' : 'PDF_PASSWORD_REQUIRED',
        incorrect ? 'Incorrect password' : 'Password required',
      );
    }
    rethrow;
  }
  final pageCount = doc.getProperty<JSNumber>('numPages'.toJS).toDartInt;

  double firstW = 595;
  double firstH = 842;
  if (pageCount > 0) {
    final pagePromise = doc.callMethod<JSPromise<JSObject>>('getPage'.toJS, 1.toJS);
    final page = await pagePromise.toDart;
    final vpOpts = JSObject();
    vpOpts.setProperty('scale'.toJS, 1.0.toJS);
    final vp = page.callMethod<JSObject>('getViewport'.toJS, vpOpts);
    firstW = vp.getProperty<JSNumber>('width'.toJS).toDartDouble;
    firstH = vp.getProperty<JSNumber>('height'.toJS).toDartDouble;
  }

  final docId = 'webpdf_${++_webDocCounter}';
  _openWebPdfs[docId] = doc;
  return PdfDocHandle(
    docId: docId,
    pageCount: pageCount,
    firstPageWidth: firstW,
    firstPageHeight: firstH,
    isEncrypted: password != null && password.isNotEmpty,
  );
}

Future<PdfPageSize> getPdfPageSizeImpl(String docId, int pageIndex) async {
  final doc = _openWebPdfs[docId];
  if (doc == null) return const PdfPageSize(width: 595, height: 842);
  final pagePromise = doc.callMethod<JSPromise<JSObject>>(
    'getPage'.toJS,
    (pageIndex + 1).toJS,
  );
  final page = await pagePromise.toDart;
  final vpOpts = JSObject();
  vpOpts.setProperty('scale'.toJS, 1.0.toJS);
  final vp = page.callMethod<JSObject>('getViewport'.toJS, vpOpts);
  return PdfPageSize(
    width: vp.getProperty<JSNumber>('width'.toJS).toDartDouble,
    height: vp.getProperty<JSNumber>('height'.toJS).toDartDouble,
  );
}

Future<Uint8List?> renderPdfPagePngImpl(
  String docId,
  int pageIndex, {
  int widthPx = 1080,
}) async {
  final doc = _openWebPdfs[docId];
  if (doc == null) return null;
  try {
    final pagePromise = doc.callMethod<JSPromise<JSObject>>(
      'getPage'.toJS,
      (pageIndex + 1).toJS,
    );
    final page = await pagePromise.toDart;
    final baseOpts = JSObject();
    baseOpts.setProperty('scale'.toJS, 1.0.toJS);
    final baseVp = page.callMethod<JSObject>('getViewport'.toJS, baseOpts);
    final baseW = baseVp.getProperty<JSNumber>('width'.toJS).toDartDouble;
    final double scale = (widthPx / (baseW > 1 ? baseW : 595)).clamp(0.5, 3.0);

    final vpOpts = JSObject();
    vpOpts.setProperty('scale'.toJS, scale.toJS);
    final vp = page.callMethod<JSObject>('getViewport'.toJS, vpOpts);
    final int cw = vp.getProperty<JSNumber>('width'.toJS).toDartDouble.round().clamp(1, 2400);
    final int ch = vp.getProperty<JSNumber>('height'.toJS).toDartDouble.round().clamp(1, 3400);

    final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement;
    canvas.width = cw;
    canvas.height = ch;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    ctx.fillStyle = '#FFFFFF'.toJS;
    ctx.fillRect(0, 0, cw, ch);

    final renderParams = JSObject();
    renderParams.setProperty('canvasContext'.toJS, ctx);
    renderParams.setProperty('viewport'.toJS, vp);
    final renderTask = page.callMethod<JSObject>('render'.toJS, renderParams);
    final donePromise =
        renderTask.getProperty<JSPromise<JSAny?>>('promise'.toJS);
    await donePromise.toDart;

    final dataUrl = canvas.toDataURL('image/png');
    final comma = dataUrl.indexOf(',');
    if (comma > 0 && comma + 1 < dataUrl.length) {
      return base64Decode(dataUrl.substring(comma + 1));
    }
    return null;
  } catch (_) {
    return null;
  }
}

Future<void> closePdfDocumentImpl(String docId) async {
  final doc = _openWebPdfs.remove(docId);
  if (doc == null) return;
  try {
    doc.callMethod<JSAny?>('destroy'.toJS);
  } catch (_) {}
}

Future<Uint8List?> getVideoThumbnailImpl(MediaLibraryItem item) async => null;

String? createWebVideoObjectUrlImpl(Uint8List bytes, String mimeType) {
  try {
    final blob = web.Blob(
      <JSAny>[bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType.isNotEmpty ? mimeType : 'video/mp4'),
    );
    return web.URL.createObjectURL(blob);
  } catch (_) {
    return null;
  }
}

void revokeWebVideoObjectUrlImpl(String? url) {
  if (url == null || url.isEmpty) return;
  try {
    web.URL.revokeObjectURL(url);
  } catch (_) {}
}

bool localFileExistsImpl(String path) => false;

Future<MediaSaveResult> saveFileToIbadiaDownloadsImpl({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
  String? subfolder,
}) async =>
    MediaSaveResult.failed;

Future<bool> overwriteOriginalFileImpl({
  String? filePath,
  String? contentUri,
  required Uint8List bytes,
}) async =>
    false;

Future<Uint8List?> readFileBytesImpl({
  String? filePath,
  String? contentUri,
  int maxBytes = 25 * 1024 * 1024,
}) async =>
    null;

Future<bool> openExternalAppImpl({
  String? filePath,
  String? contentUri,
  required String mimeType,
}) async =>
    false;

Future<MediaSaveResult> captureVideoFrameImpl({
  String? filePath,
  String? contentUri,
  required int positionMs,
  required String fileName,
}) async =>
    MediaSaveResult.failed;

Future<MediaSaveResult> saveFlattenedPdfImpl({
  String? filePath,
  String? contentUri,
  required String strokesByPageJson,
  required String outputMode,
  required String fileName,
}) async =>
    MediaSaveResult.failed;

Future<double?> getScreenBrightnessImpl() async => null;

Future<void> setScreenBrightnessImpl(double? brightness) async {}

Future<double?> getSystemVolumeImpl() async => null;

Future<void> setSystemVolumeImpl(double volume) async {}

Future<List<MediaLibraryItem>> scanMediaSinceImpl(int sinceEpochMs) async =>
    const [];

Future<Uint8List?> getPdfThumbnailImpl(MediaLibraryItem item) async => null;

Future<Uint8List?> getImageThumbnailImpl(MediaLibraryItem item) async {
  if (item.webBytes != null && item.webBytes!.isNotEmpty) {
    return Uint8List.fromList(item.webBytes!);
  }
  return null;
}

Future<Map<String, dynamic>> searchPdfTextImpl({
  String? docId,
  String? filePath,
  String? contentUri,
  required String query,
}) async {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty || docId == null) {
    return {'hasText': false, 'hits': const <PdfSearchHit>[]};
  }
  final doc = _openWebPdfs[docId];
  if (doc == null) {
    return {'hasText': false, 'hits': const <PdfSearchHit>[]};
  }
  try {
    final pageCount = doc.getProperty<JSNumber>('numPages'.toJS).toDartInt;
    final hits = <PdfSearchHit>[];
    bool hasText = false;
    final maxPages = pageCount > 300 ? 300 : pageCount;
    for (int i = 0; i < maxPages; i++) {
      final pagePromise = doc.callMethod<JSPromise<JSObject>>(
        'getPage'.toJS,
        (i + 1).toJS,
      );
      final page = await pagePromise.toDart;
      final tcPromise =
          page.callMethod<JSPromise<JSObject>>('getTextContent'.toJS);
      final tc = await tcPromise.toDart;
      final vp = page.callMethod<JSObject>(
        'getViewport'.toJS,
        <String, Object>{'scale': 1.0}.jsify(),
      );
      final vpW = vp.getProperty<JSNumber>('width'.toJS).toDartDouble;
      final vpH = vp.getProperty<JSNumber>('height'.toJS).toDartDouble;
      final items = tc.getProperty<JSArray<JSObject>>('items'.toJS).toDart;
      final buf = StringBuffer();
      final hitRects = <Rect>[];
      int count = 0;
      int first = -1;
      for (final item in items) {
        final sObj = item.getProperty<JSString?>('str'.toJS);
        final str = sObj?.toDart ?? '';
        if (str.isEmpty) continue;
        final curStart = buf.length;
        buf.write(str);
        buf.write(' ');
        final strLower = str.toLowerCase();
        if (strLower.contains(needle) && vpW > 0 && vpH > 0) {
          final tr = item.getProperty<JSArray<JSNumber>?>('transform'.toJS);
          final wNum = item.getProperty<JSNumber?>('width'.toJS);
          final hNum = item.getProperty<JSNumber?>('height'.toJS);
          if (tr != null) {
            final tList = tr.toDart;
            if (tList.length >= 6) {
              final tx = tList[4].toDartDouble;
              final ty = tList[5].toDartDouble;
              final w = (wNum?.toDartDouble ?? 0).abs();
              final hRaw = (hNum?.toDartDouble ?? 0).abs();
              final h = hRaw > 1 ? hRaw : tList[0].toDartDouble.abs().clamp(6.0, 48.0);
              final l = (tx / vpW).clamp(0.0, 1.0);
              final b = ((vpH - ty) / vpH).clamp(0.0, 1.0);
              final t = ((vpH - ty - h) / vpH).clamp(0.0, 1.0);
              final r = ((tx + (w > 2 ? w : 40)) / vpW).clamp(0.0, 1.0);
              if (r > l && b > t) {
                hitRects.add(Rect.fromLTRB(l, t, r, b));
              }
            }
          }
          if (first < 0) first = curStart + strLower.indexOf(needle);
        }
      }
      final pageText = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (pageText.isNotEmpty) hasText = true;
      final lower = pageText.toLowerCase();
      int from = 0;
      first = -1;
      while (true) {
        final idx = lower.indexOf(needle, from);
        if (idx < 0) break;
        if (first < 0) first = idx;
        count++;
        from = idx + needle.length;
      }
      if (count > 0 && first >= 0) {
        final sStart = first > 35 ? first - 35 : 0;
        final sEnd = (first + needle.length + 45) < pageText.length
            ? (first + needle.length + 45)
            : pageText.length;
        final focusY = hitRects.isNotEmpty
            ? ((hitRects.first.top + hitRects.first.bottom) / 2.0)
            : (first / (pageText.isEmpty ? 1 : pageText.length))
                .clamp(0.05, 0.90);
        hits.add(
          PdfSearchHit(
            pageIndex: i,
            snippet: pageText.substring(sStart, sEnd),
            matchCount: count,
            focusY: focusY,
            source: 'web',
            rects: hitRects,
          ),
        );
      }
    }
    return {'hasText': hasText, 'hits': hits};
  } catch (_) {
    return {'hasText': false, 'hits': const <PdfSearchHit>[]};
  }
}

bool isPdfSecuritySupportedImpl() => false;

Future<Map<String, dynamic>> extractPdfPageTextImpl({
  String? docId,
  String? filePath,
  String? contentUri,
  required int pageIndex,
  double yNorm = 0.5,
}) async {
  if (docId == null || pageIndex < 0) {
    return {'hasText': false, 'text': '', 'paragraph': ''};
  }
  final doc = _openWebPdfs[docId];
  if (doc == null) return {'hasText': false, 'text': '', 'paragraph': ''};
  try {
    final pageCount = doc.getProperty<JSNumber>('numPages'.toJS).toDartInt;
    if (pageIndex >= pageCount) {
      return {'hasText': false, 'text': '', 'paragraph': ''};
    }
    final page = await doc
        .callMethod<JSPromise<JSObject>>('getPage'.toJS, (pageIndex + 1).toJS)
        .toDart;
    final tc = await page
        .callMethod<JSPromise<JSObject>>('getTextContent'.toJS)
        .toDart;
    final items = tc.getProperty<JSArray<JSObject>>('items'.toJS).toDart;
    final buf = StringBuffer();
    double? lastY;
    for (final item in items) {
      final s = item.getProperty<JSString?>('str'.toJS)?.toDart ?? '';
      if (s.isEmpty) continue;
      final tr = item.getProperty<JSArray<JSNumber>?>('transform'.toJS);
      double? y;
      if (tr != null) {
        final tList = tr.toDart;
        if (tList.length >= 6) y = tList[5].toDartDouble;
      }
      if (lastY != null && y != null && (y - lastY).abs() > 14.0) {
        buf.write('\n\n');
      } else if (lastY != null && y != null && (y - lastY).abs() > 4.0) {
        buf.write('\n');
      } else if (buf.isNotEmpty) {
        buf.write(' ');
      }
      buf.write(s);
      if (y != null) lastY = y;
    }
    final text = buf.toString().trim();
    if (text.isEmpty) {
      return {'hasText': false, 'text': '', 'paragraph': ''};
    }
    final paras = text
        .split(RegExp(r'\n\s*\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final safeY = yNorm.clamp(0.0, 0.999);
    final idx = paras.isEmpty
        ? 0
        : (safeY * paras.length).floor().clamp(0, paras.length - 1);
    return {
      'hasText': true,
      'text': text,
      'paragraph': paras.isNotEmpty ? paras[idx] : text,
    };
  } catch (_) {
    return {'hasText': false, 'text': '', 'paragraph': ''};
  }
}

Future<bool> checkPdfEncryptedImpl({
  String? filePath,
  String? contentUri,
}) async =>
    false;

Future<Map<String, dynamic>> lockPdfDocumentImpl({
  String? filePath,
  String? contentUri,
  required String password,
  required String outputMode,
  required String fileName,
}) async =>
    {'saved': false, 'error': 'Supported on Android'};

Future<Map<String, dynamic>> removePdfPasswordImpl({
  String? filePath,
  String? contentUri,
  required String currentPassword,
  required String outputMode,
  required String fileName,
}) async =>
    {'saved': false, 'error': 'Supported on Android'};

Future<List<String>> renderPdfPagesToPngFilesImpl({
  String? filePath,
  String? contentUri,
  List<int>? pageIndices,
  int widthPx = 2200,
  String baseName = 'page',
}) async =>
    const [];

Future<String?> exportPdfPagesToFileImpl({
  String? filePath,
  String? contentUri,
  List<int>? pageIndices,
  String strokesByPageJson = '{}',
  String masksByPageJson = '{}',
  bool includeEdits = false,
  String baseName = 'document',
}) async =>
    null;

Future<bool> printPdfDocumentImpl({
  String? filePath,
  String? contentUri,
  Uint8List? webBytes,
  String jobName = 'Ibadia PDF',
  String strokesByPageJson = '{}',
  String masksByPageJson = '{}',
  bool includeEdits = false,
}) async {
  if (webBytes == null || webBytes.isEmpty) return false;
  try {
    final blob = web.Blob(
      <JSAny>[webBytes.toJS].toJS,
      web.BlobPropertyBag(type: 'application/pdf'),
    );
    final url = web.URL.createObjectURL(blob);
    final iframe = web.document.createElement('iframe') as web.HTMLIFrameElement
      ..src = url
      ..style.position = 'fixed'
      ..style.right = '0'
      ..style.bottom = '0'
      ..style.width = '0'
      ..style.height = '0'
      ..style.border = '0';
    web.document.body?.appendChild(iframe);
    iframe.onload = (web.Event _) {
      try {
        iframe.contentWindow?.focus();
        iframe.contentWindow?.print();
      } catch (_) {}
      Future<void>.delayed(const Duration(seconds: 60), () {
        try {
          iframe.remove();
          web.URL.revokeObjectURL(url);
        } catch (_) {}
      });
    }.toJS;
    return true;
  } catch (_) {
    return false;
  }
}

Future<MediaRenameResult> renameDeviceFileImpl({
  String? filePath,
  String? contentUri,
  required String newFullFileName,
}) async =>
    const MediaRenameResult(renamed: false, fallbackMetaOnly: true);

Future<Map<String, dynamic>> moveFileToTrashImpl({
  String? filePath,
  String? contentUri,
  required String trashId,
  required String originalName,
}) async =>
    {'ok': false};

Future<bool> restoreFileFromTrashImpl({
  required String trashPath,
  required String originalPath,
}) async =>
    false;

Future<bool> deleteTrashedFileImpl(String trashPath) async => false;

Future<bool> isPipSupportedImpl() async => false;

Future<bool> enterPipModeImpl({
  double aspectW = 16,
  double aspectH = 9,
}) async =>
    false;

Future<bool> startVideoBgAudioImpl({
  String? filePath,
  String? contentUri,
  required String title,
  required int positionMs,
}) async =>
    false;

Future<int> stopVideoBgAudioImpl() async => 0;

Future<Map<String, dynamic>> getVideoBgAudioStateImpl() async =>
    {'active': false, 'playing': false, 'positionMs': 0, 'title': ''};

Future<Map<String, dynamic>> getSharedSyncStatusImpl() async =>
    {'supported': false, 'hasAccess': true, 'rootPath': ''};

Future<String?> readSharedSyncJsonImpl(String storeName) async => null;

Future<bool> writeSharedSyncJsonImpl(String storeName, String content) async =>
    false;

Future<String?> writeSharedWhiteboardMediaImpl({
  required String fileName,
  required Uint8List bytes,
}) async =>
    null;

Future<Uint8List?> readSharedWhiteboardMediaImpl(String fileName) async => null;

Future<bool> deleteSharedWhiteboardMediaImpl(String fileName) async => false;
