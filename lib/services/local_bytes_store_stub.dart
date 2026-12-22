import 'dart:convert';
import 'dart:typed_data';

Future<String> persistWhiteboardImageBytesImpl({
  required String id,
  required Uint8List bytes,
  String extension = 'png',
}) async {
  final safeExt = extension.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final mime = switch (safeExt) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'bmp' => 'image/bmp',
    _ => 'image/png',
  };
  final b64 = base64Encode(bytes);
  return 'data:$mime;base64,$b64';
}

Future<Uint8List?> loadWhiteboardImageBytesImpl(String sourceRef) async {
  try {
    if (sourceRef.startsWith('data:')) {
      final commaIdx = sourceRef.indexOf(',');
      if (commaIdx > 0 && commaIdx + 1 < sourceRef.length) {
        return base64Decode(sourceRef.substring(commaIdx + 1));
      }
    }
    return null;
  } catch (_) {
    return null;
  }
}

Future<void> deleteWhiteboardImageRefImpl(String sourceRef) async {}
