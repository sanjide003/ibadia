import 'dart:typed_data';

import 'media_library_bridge_web.dart'
    if (dart.library.io) 'media_library_bridge_io.dart' as impl;
import 'media_library_models.dart';

typedef ExternalMediaHandler = void Function(MediaLibraryItem item);
typedef MediaLibraryChangedHandler = void Function();
typedef PipModeChangedHandler = void Function(bool inPipMode);

/// Cross-platform bridge for device storage scanning, Open With intents,
/// native Android PdfRenderer / Web pdf.js rendering, video/PDF thumbnails,
/// offline PDF text search, real rename, Trash, and Web Blob URL management.
class MediaLibraryBridge {
  MediaLibraryBridge._();
  static final MediaLibraryBridge instance = MediaLibraryBridge._();

  bool get isNativeAutoScanSupported => impl.isNativeAutoScanSupportedImpl();

  void setOnExternalFileHandler(ExternalMediaHandler? handler) {
    impl.setOnExternalFileHandlerImpl(handler);
  }

  void setOnMediaChangedHandler(MediaLibraryChangedHandler? handler) {
    impl.setOnMediaChangedHandlerImpl(handler);
  }

  void setOnPipModeChangedHandler(PipModeChangedHandler? handler) {
    impl.setOnPipModeChangedHandlerImpl(handler);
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
    String? password,
  }) {
    return impl.openPdfDocumentImpl(
      filePath: filePath,
      contentUri: contentUri,
      webBytes: webBytes,
      password: password,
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

  /// Saves bytes into `Download/Ibadia` (or `Download/Ibadia/<subfolder>`) on Android.
  /// Returns [MediaSaveResult] (`saved == false` when not handled natively, e.g. Web).
  Future<MediaSaveResult> saveFileToIbadiaDownloads({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String? subfolder,
  }) {
    return impl.saveFileToIbadiaDownloadsImpl(
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
      subfolder: subfolder,
    );
  }

  Future<bool> overwriteOriginalFile({
    String? filePath,
    String? contentUri,
    required Uint8List bytes,
  }) {
    return impl.overwriteOriginalFileImpl(
      filePath: filePath,
      contentUri: contentUri,
      bytes: bytes,
    );
  }

  Future<Uint8List?> readFileBytes({
    String? filePath,
    String? contentUri,
    int maxBytes = 25 * 1024 * 1024,
  }) {
    return impl.readFileBytesImpl(
      filePath: filePath,
      contentUri: contentUri,
      maxBytes: maxBytes,
    );
  }

  Future<bool> openExternalApp({
    String? filePath,
    String? contentUri,
    required String mimeType,
  }) {
    return impl.openExternalAppImpl(
      filePath: filePath,
      contentUri: contentUri,
      mimeType: mimeType,
    );
  }

  Future<MediaSaveResult> captureVideoFrame({
    String? filePath,
    String? contentUri,
    required int positionMs,
    required String fileName,
  }) {
    return impl.captureVideoFrameImpl(
      filePath: filePath,
      contentUri: contentUri,
      positionMs: positionMs,
      fileName: fileName,
    );
  }

  Future<MediaSaveResult> saveFlattenedPdf({
    String? filePath,
    String? contentUri,
    required String strokesByPageJson,
    required String outputMode,
    required String fileName,
  }) {
    return impl.saveFlattenedPdfImpl(
      filePath: filePath,
      contentUri: contentUri,
      strokesByPageJson: strokesByPageJson,
      outputMode: outputMode,
      fileName: fileName,
    );
  }

  Future<double?> getScreenBrightness() => impl.getScreenBrightnessImpl();

  Future<void> setScreenBrightness(double? brightness) =>
      impl.setScreenBrightnessImpl(brightness);

  Future<double?> getSystemVolume() => impl.getSystemVolumeImpl();

  Future<void> setSystemVolume(double volume) =>
      impl.setSystemVolumeImpl(volume);

  Future<List<MediaLibraryItem>> scanMediaSince(int sinceEpochMs) =>
      impl.scanMediaSinceImpl(sinceEpochMs);

  Future<Uint8List?> getPdfThumbnail(MediaLibraryItem item) =>
      impl.getPdfThumbnailImpl(item);

  Future<Uint8List?> getImageThumbnail(MediaLibraryItem item) =>
      impl.getImageThumbnailImpl(item);

  Future<Map<String, dynamic>> searchPdfText({
    String? docId,
    String? filePath,
    String? contentUri,
    required String query,
  }) =>
      impl.searchPdfTextImpl(
        docId: docId,
        filePath: filePath,
        contentUri: contentUri,
        query: query,
      );

  bool get isPdfSecuritySupported => impl.isPdfSecuritySupportedImpl();

  Future<Map<String, dynamic>> extractPdfPageText({
    String? docId,
    String? filePath,
    String? contentUri,
    required int pageIndex,
    double yNorm = 0.5,
  }) =>
      impl.extractPdfPageTextImpl(
        docId: docId,
        filePath: filePath,
        contentUri: contentUri,
        pageIndex: pageIndex,
        yNorm: yNorm,
      );

  Future<bool> checkPdfEncrypted({
    String? filePath,
    String? contentUri,
  }) =>
      impl.checkPdfEncryptedImpl(
        filePath: filePath,
        contentUri: contentUri,
      );

  Future<Map<String, dynamic>> lockPdfDocument({
    String? filePath,
    String? contentUri,
    required String password,
    required String outputMode,
    required String fileName,
  }) =>
      impl.lockPdfDocumentImpl(
        filePath: filePath,
        contentUri: contentUri,
        password: password,
        outputMode: outputMode,
        fileName: fileName,
      );

  Future<Map<String, dynamic>> removePdfPassword({
    String? filePath,
    String? contentUri,
    required String currentPassword,
    required String outputMode,
    required String fileName,
  }) =>
      impl.removePdfPasswordImpl(
        filePath: filePath,
        contentUri: contentUri,
        currentPassword: currentPassword,
        outputMode: outputMode,
        fileName: fileName,
      );

  /// Renders the specified PDF pages (or all pages when [pageIndices] is null/empty)
  /// into high-quality lossless PNG files in the app cache directory for sharing.
  Future<List<String>> renderPdfPagesToPngFiles({
    String? filePath,
    String? contentUri,
    List<int>? pageIndices,
    int widthPx = 2200,
    String baseName = 'page',
  }) =>
      impl.renderPdfPagesToPngFilesImpl(
        filePath: filePath,
        contentUri: contentUri,
        pageIndices: pageIndices,
        widthPx: widthPx,
        baseName: baseName,
      );

  /// Exports selected PDF pages (or all when [pageIndices] is null/empty) into a temporary PDF file,
  /// optionally baking in visible ink strokes and currently hidden masks.
  Future<String?> exportPdfPagesToFile({
    String? filePath,
    String? contentUri,
    List<int>? pageIndices,
    String strokesByPageJson = '{}',
    String masksByPageJson = '{}',
    bool includeEdits = false,
    String baseName = 'document',
  }) =>
      impl.exportPdfPagesToFileImpl(
        filePath: filePath,
        contentUri: contentUri,
        pageIndices: pageIndices,
        strokesByPageJson: strokesByPageJson,
        masksByPageJson: masksByPageJson,
        includeEdits: includeEdits,
        baseName: baseName,
      );

  /// Launches the platform print dialog (Android PrintManager or Web browser print)
  /// for either the original PDF or a version containing visible ink & hidden masks.
  Future<bool> printPdfDocument({
    String? filePath,
    String? contentUri,
    Uint8List? webBytes,
    String jobName = 'Ibadia PDF',
    String strokesByPageJson = '{}',
    String masksByPageJson = '{}',
    bool includeEdits = false,
  }) =>
      impl.printPdfDocumentImpl(
        filePath: filePath,
        contentUri: contentUri,
        webBytes: webBytes,
        jobName: jobName,
        strokesByPageJson: strokesByPageJson,
        masksByPageJson: masksByPageJson,
        includeEdits: includeEdits,
      );

  Future<MediaRenameResult> renameDeviceFile({
    String? filePath,
    String? contentUri,
    required String newFullFileName,
  }) =>
      impl.renameDeviceFileImpl(
        filePath: filePath,
        contentUri: contentUri,
        newFullFileName: newFullFileName,
      );

  Future<Map<String, dynamic>> moveFileToTrash({
    String? filePath,
    String? contentUri,
    required String trashId,
    required String originalName,
  }) =>
      impl.moveFileToTrashImpl(
        filePath: filePath,
        contentUri: contentUri,
        trashId: trashId,
        originalName: originalName,
      );

  Future<bool> restoreFileFromTrash({
    required String trashPath,
    required String originalPath,
  }) =>
      impl.restoreFileFromTrashImpl(
        trashPath: trashPath,
        originalPath: originalPath,
      );

  Future<bool> deleteTrashedFile(String trashPath) =>
      impl.deleteTrashedFileImpl(trashPath);

  Future<bool> isPipSupported() => impl.isPipSupportedImpl();

  Future<bool> enterPipMode({double aspectW = 16, double aspectH = 9}) =>
      impl.enterPipModeImpl(aspectW: aspectW, aspectH: aspectH);

  Future<bool> startVideoBgAudio({
    String? filePath,
    String? contentUri,
    required String title,
    required int positionMs,
  }) =>
      impl.startVideoBgAudioImpl(
        filePath: filePath,
        contentUri: contentUri,
        title: title,
        positionMs: positionMs,
      );

  Future<int> stopVideoBgAudio() => impl.stopVideoBgAudioImpl();

  Future<Map<String, dynamic>> getVideoBgAudioState() =>
      impl.getVideoBgAudioStateImpl();

  // ----- Shared Cross-App Sync (Download/Ibadia/.sync & Whiteboard/Media) -----

  Future<Map<String, dynamic>> getSharedSyncStatus() =>
      impl.getSharedSyncStatusImpl();

  Future<String?> readSharedSyncJson(String storeName) =>
      impl.readSharedSyncJsonImpl(storeName);

  Future<bool> writeSharedSyncJson(String storeName, String content) =>
      impl.writeSharedSyncJsonImpl(storeName, content);

  Future<String?> writeSharedWhiteboardMedia({
    required String fileName,
    required Uint8List bytes,
  }) =>
      impl.writeSharedWhiteboardMediaImpl(fileName: fileName, bytes: bytes);

  Future<Uint8List?> readSharedWhiteboardMedia(String fileName) =>
      impl.readSharedWhiteboardMediaImpl(fileName);

  Future<bool> deleteSharedWhiteboardMedia(String fileName) =>
      impl.deleteSharedWhiteboardMediaImpl(fileName);
}
