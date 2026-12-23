import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'document_scanner_bridge.dart';

const MethodChannel _scannerChannel = MethodChannel('com.ibadia/scanner');

bool isNativeOpenCvSupportedImpl() => Platform.isAndroid;

Future<bool> initScannerImpl() async {
  if (!Platform.isAndroid) return false;
  try {
    final res = await _scannerChannel.invokeMethod<bool>('initScanner');
    return res ?? false;
  } catch (_) {
    return false;
  }
}

List<Offset> _parseCorners(dynamic raw) {
  if (raw is List && raw.length >= 8) {
    return [
      Offset((raw[0] as num).toDouble().clamp(0.0, 1.0),
          (raw[1] as num).toDouble().clamp(0.0, 1.0)),
      Offset((raw[2] as num).toDouble().clamp(0.0, 1.0),
          (raw[3] as num).toDouble().clamp(0.0, 1.0)),
      Offset((raw[4] as num).toDouble().clamp(0.0, 1.0),
          (raw[5] as num).toDouble().clamp(0.0, 1.0)),
      Offset((raw[6] as num).toDouble().clamp(0.0, 1.0),
          (raw[7] as num).toDouble().clamp(0.0, 1.0)),
    ];
  }
  return ScanQuadResult.fullQuad;
}

Future<ScanQuadResult> detectQuadFromYPlaneImpl({
  required Uint8List yBytes,
  required int width,
  required int height,
  required int rowStride,
  required int sensorOrientation,
}) async {
  if (!Platform.isAndroid) return ScanQuadResult.empty;
  try {
    final res = await _scannerChannel.invokeMapMethod<String, dynamic>(
      'detectQuadFromYPlane',
      {
        'yBytes': yBytes,
        'width': width,
        'height': height,
        'rowStride': rowStride,
        'sensorOrientation': sensorOrientation,
      },
    );
    if (res == null) return ScanQuadResult.empty;
    final found = (res['found'] as bool?) ?? false;
    final busy = (res['busy'] as bool?) ?? false;
    return ScanQuadResult(
      found: found,
      busy: busy,
      corners: found ? _parseCorners(res['corners']) : ScanQuadResult.fullQuad,
      areaRatio: (res['areaRatio'] as num?)?.toDouble() ?? 0.0,
    );
  } catch (_) {
    return ScanQuadResult.empty;
  }
}

Future<ScanQuadResult> detectQuadFromFileImpl(String path) async {
  if (!Platform.isAndroid || path.isEmpty) return ScanQuadResult.empty;
  try {
    final res = await _scannerChannel.invokeMapMethod<String, dynamic>(
      'detectQuadFromFile',
      {'path': path},
    );
    if (res == null) return ScanQuadResult.empty;
    final found = (res['found'] as bool?) ?? false;
    return ScanQuadResult(
      found: found,
      corners: found ? _parseCorners(res['corners']) : ScanQuadResult.fullQuad,
      areaRatio: (res['areaRatio'] as num?)?.toDouble() ?? 0.0,
      width: (res['width'] as num?)?.toInt() ?? 0,
      height: (res['height'] as num?)?.toInt() ?? 0,
    );
  } catch (_) {
    return ScanQuadResult.empty;
  }
}

Future<Directory> _scannerCacheDir() async {
  final root = await getTemporaryDirectory();
  final dir = Directory('${root.path}/ibadia_scanner');
  if (!dir.existsSync()) {
    await dir.create(recursive: true);
  }
  return dir;
}

Future<ScanProcessedResult> processDocumentPageImpl({
  required String sourcePath,
  Uint8List? sourceBytes,
  required List<Offset> corners,
  required ScanFilterMode filter,
  required int quarterTurns,
  required String outputFileName,
  int maxDim = 2200,
}) async {
  if (!Platform.isAndroid) {
    return ScanProcessedResult(
      ok: sourceBytes != null || sourcePath.isNotEmpty,
      path: sourcePath,
      bytes: sourceBytes,
    );
  }
  try {
    String effectiveSource = sourcePath;
    if (effectiveSource.isEmpty && sourceBytes != null) {
      final saved =
          await writeTempSourceBytesImpl(sourceBytes, 'src_$outputFileName');
      if (saved == null) {
        return const ScanProcessedResult(ok: false, error: 'write_src_failed');
      }
      effectiveSource = saved;
    }
    final dir = await _scannerCacheDir();
    final outPath = '${dir.path}/$outputFileName';
    final flatCorners = <double>[];
    final safeCorners = corners.length == 4 ? corners : ScanQuadResult.fullQuad;
    for (final p in safeCorners) {
      flatCorners.add(p.dx.clamp(0.0, 1.0));
      flatCorners.add(p.dy.clamp(0.0, 1.0));
    }
    final res = await _scannerChannel.invokeMapMethod<String, dynamic>(
      'processDocumentPage',
      {
        'sourcePath': effectiveSource,
        'outputPath': outPath,
        'corners': flatCorners,
        'filter': filter.name,
        'quarterTurns': quarterTurns,
        'maxDim': maxDim,
      },
    );
    if (res == null || res['ok'] != true) {
      return ScanProcessedResult(
        ok: false,
        error: (res?['error'] as String?) ?? 'process_failed',
      );
    }
    final finalPath = (res['path'] as String?) ?? outPath;
    final bytes = await readLocalFileBytesImpl(finalPath);
    return ScanProcessedResult(
      ok: bytes != null && bytes.isNotEmpty,
      path: finalPath,
      bytes: bytes,
      width: (res['width'] as num?)?.toInt() ?? 0,
      height: (res['height'] as num?)?.toInt() ?? 0,
    );
  } catch (e) {
    return ScanProcessedResult(ok: false, error: e.toString());
  }
}

Future<Uint8List?> readLocalFileBytesImpl(String path) async {
  if (path.isEmpty) return null;
  try {
    final f = File(path);
    if (!f.existsSync()) return null;
    return await f.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<String?> writeTempSourceBytesImpl(
  Uint8List bytes,
  String fileName,
) async {
  try {
    final dir = await _scannerCacheDir();
    final f = File('${dir.path}/$fileName');
    await f.writeAsBytes(bytes, flush: true);
    return f.path;
  } catch (_) {
    return null;
  }
}

Future<void> cleanupTempFilesImpl() async {
  if (!Platform.isAndroid) return;
  try {
    await _scannerChannel.invokeMethod<bool>('cleanupScannerTempFiles');
  } catch (_) {}
}
