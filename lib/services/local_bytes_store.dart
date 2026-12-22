import 'dart:typed_data';

import 'local_bytes_store_stub.dart'
    if (dart.library.io) 'local_bytes_store_io.dart' as impl;

/// Saves image bytes for Whiteboard persistence.
/// On Android/IO writes to app documents directory and returns `file:<path>`.
/// On Web returns a compact `data:image/...;base64,...` URI.
Future<String> persistWhiteboardImageBytes({
  required String id,
  required Uint8List bytes,
  String extension = 'png',
}) {
  return impl.persistWhiteboardImageBytesImpl(
    id: id,
    bytes: bytes,
    extension: extension,
  );
}

/// Reads back persisted Whiteboard image bytes from `file:<path>` or `data:...`.
Future<Uint8List?> loadWhiteboardImageBytes(String sourceRef) {
  return impl.loadWhiteboardImageBytesImpl(sourceRef);
}

/// Deletes a persisted file if stored locally (no-op for data URIs).
Future<void> deleteWhiteboardImageRef(String sourceRef) {
  return impl.deleteWhiteboardImageRefImpl(sourceRef);
}
