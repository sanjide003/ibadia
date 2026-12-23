import 'dart:typed_data';
import 'dart:ui';

import 'document_scanner_bridge.dart';

bool isNativeOpenCvSupportedImpl() => false;

Future<bool> initScannerImpl() async => false;

Future<ScanQuadResult> detectQuadFromYPlaneImpl({
  required Uint8List yBytes,
  required int width,
  required int height,
  required int rowStride,
  required int sensorOrientation,
}) async =>
    ScanQuadResult.empty;

Future<ScanQuadResult> detectQuadFromFileImpl(String path) async =>
    ScanQuadResult.empty;

Future<ScanProcessedResult> processDocumentPageImpl({
  required String sourcePath,
  Uint8List? sourceBytes,
  required List<Offset> corners,
  required ScanFilterMode filter,
  required int quarterTurns,
  required String outputFileName,
  int maxDim = 2200,
}) async {
  if (sourceBytes == null || sourceBytes.isEmpty) {
    return const ScanProcessedResult(ok: false, error: 'web_no_bytes');
  }
  return ScanProcessedResult(
    ok: true,
    path: sourcePath,
    bytes: sourceBytes,
  );
}

Future<Uint8List?> readLocalFileBytesImpl(String path) async => null;

Future<String?> writeTempSourceBytesImpl(
  Uint8List bytes,
  String fileName,
) async =>
    null;

Future<void> cleanupTempFilesImpl() async {}
