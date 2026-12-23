import 'dart:typed_data';
import 'dart:ui';

import 'document_scanner_bridge_web.dart'
    if (dart.library.io) 'document_scanner_bridge_io.dart' as impl;

enum ScanFilterMode { original, magicColor, grayscale, bwDocument }

enum ScanPageSizePreset { a4, letter, fitImage }

class ScanQuadResult {
  final bool found;
  final bool busy;
  final List<Offset> corners; // Always 4 points [TL, TR, BR, BL] normalized 0..1
  final double areaRatio;
  final int width;
  final int height;

  const ScanQuadResult({
    required this.found,
    required this.corners,
    this.busy = false,
    this.areaRatio = 0.0,
    this.width = 0,
    this.height = 0,
  });

  static const List<Offset> fullQuad = [
    Offset(0.03, 0.03),
    Offset(0.97, 0.03),
    Offset(0.97, 0.97),
    Offset(0.03, 0.97),
  ];

  static const ScanQuadResult empty = ScanQuadResult(
    found: false,
    corners: fullQuad,
  );
}

class ScanProcessedResult {
  final bool ok;
  final String path;
  final Uint8List? bytes;
  final int width;
  final int height;
  final String error;

  const ScanProcessedResult({
    required this.ok,
    this.path = '',
    this.bytes,
    this.width = 0,
    this.height = 0,
    this.error = '',
  });
}

/// Cross-platform bridge for the built-in offline OpenCV Document Scanner.
/// On Android, uses bundled `org.opencv:opencv:4.14.0` via `com.ibadia/scanner`.
/// On Web, provides graceful in-memory fallback for Gallery-to-PDF.
class DocumentScannerBridge {
  DocumentScannerBridge._();
  static final DocumentScannerBridge instance = DocumentScannerBridge._();

  bool get isNativeOpenCvSupported => impl.isNativeOpenCvSupportedImpl();

  Future<bool> initScanner() => impl.initScannerImpl();

  Future<ScanQuadResult> detectQuadFromYPlane({
    required Uint8List yBytes,
    required int width,
    required int height,
    required int rowStride,
    required int sensorOrientation,
  }) =>
      impl.detectQuadFromYPlaneImpl(
        yBytes: yBytes,
        width: width,
        height: height,
        rowStride: rowStride,
        sensorOrientation: sensorOrientation,
      );

  Future<ScanQuadResult> detectQuadFromFile(String path) =>
      impl.detectQuadFromFileImpl(path);

  Future<ScanProcessedResult> processDocumentPage({
    required String sourcePath,
    Uint8List? sourceBytes,
    required List<Offset> corners,
    required ScanFilterMode filter,
    required int quarterTurns,
    required String outputFileName,
    int maxDim = 2200,
  }) =>
      impl.processDocumentPageImpl(
        sourcePath: sourcePath,
        sourceBytes: sourceBytes,
        corners: corners,
        filter: filter,
        quarterTurns: quarterTurns,
        outputFileName: outputFileName,
        maxDim: maxDim,
      );

  Future<Uint8List?> readLocalFileBytes(String path) =>
      impl.readLocalFileBytesImpl(path);

  Future<String?> writeTempSourceBytes(Uint8List bytes, String fileName) =>
      impl.writeTempSourceBytesImpl(bytes, fileName);

  Future<void> cleanupTempFiles() => impl.cleanupTempFilesImpl();
}
