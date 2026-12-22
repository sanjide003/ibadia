import 'dart:typed_data';

import 'media_library_bridge_web.dart'
    if (dart.library.io) 'media_library_bridge_io.dart' as impl;
import 'media_library_models.dart';

typedef ExternalMediaHandler = void Function(MediaLibraryItem item);

/// Cross-platform bridge for device storage scanning, Open With intents,
/// native Android PdfRenderer / Web pdf.js rendering, video thumbnails,
/// and Web Blob URL management.
class MediaLibraryBridge {
  MediaLibraryBridge._();
  static final MediaLibraryBridge instance = MediaLibraryBridge._();

  bool get isNativeAutoScanSupported => impl.isNativeAutoScanSupportedImpl();

  void setOnExternalFileHandler(ExternalMediaHandler? handler) {
    impl.setOnExternalFileHandlerImpl(handler);
  }

  Future<MediaLibraryItem?> consumeInitialExternalFile() {
    return impl.consumeInitialExternalFileImpl();
  }

  Future<StoragePermissionInfo> getStoragePermissionStatus() {
    return impl.getStoragePermissionStatusImpl();
  }

  Future<bool> requestAllFilesAccess() {
    return impl.requestAllFilesAccessImpl();
  }

  Future<List<MediaLibraryItem>> scanAllDeviceMedia() {
    return impl.scanAllDeviceMediaImpl();
  }

  Future<PdfDocHandle> openPdfDocument({
    String? filePath,
    String? contentUri,
    Uint8List? webBytes,
  }) {
    return impl.openPdfDocumentImpl(
      filePath: filePath,
      contentUri: contentUri,
      webBytes: webBytes,
    );
  }

  Future<PdfPageSize> getPdfPageSize(String docId, int pageIndex) {
    return impl.getPdfPageSizeImpl(docId, pageIndex);
  }

  Future<Uint8List?> renderPdfPagePng(
    String docId,
    int pageIndex, {
    int widthPx = 1080,
  }) {
    return impl.renderPdfPagePngImpl(docId, pageIndex, widthPx: widthPx);
  }

  Future<void> closePdfDocument(String docId) {
    return impl.closePdfDocumentImpl(docId);
  }

  Future<Uint8List?> getVideoThumbnail(MediaLibraryItem item) {
    return impl.getVideoThumbnailImpl(item);
  }

  String? createWebVideoObjectUrl(Uint8List bytes, String mimeType) {
    return impl.createWebVideoObjectUrlImpl(bytes, mimeType);
  }

  void revokeWebVideoObjectUrl(String? url) {
    impl.revokeWebVideoObjectUrlImpl(url);
  }

  /// Checks whether a local file path exists on disk (always false on Web).
  bool localFileExists(String path) {
    return impl.localFileExistsImpl(path);
  }
}
