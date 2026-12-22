import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<String> persistWhiteboardImageBytesImpl({
  required String id,
  required Uint8List bytes,
  String extension = 'png',
}) async {
  try {
    final safeExt = extension
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    final ext = safeExt.isEmpty ? 'png' : safeExt;
    final dir = await getApplicationDocumentsDirectory();
    final wbDir = Directory('${dir.path}/whiteboard_images');
    if (!await wbDir.exists()) {
      await wbDir.create(recursive: true);
    }
    final safeId = id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${wbDir.path}/$safeId.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return 'file:${file.path}';
  } catch (_) {
    final b64 = base64Encode(bytes);
    return 'data:image/png;base64,$b64';
  }
}

Future<Uint8List?> loadWhiteboardImageBytesImpl(String sourceRef) async {
  try {
    if (sourceRef.startsWith('file:')) {
      final path = sourceRef.substring(5);
      final file = File(path);
      if (await file.exists()) {
        return await file.readAsBytes();
      }
      return null;
    }
    if (sourceRef.startsWith('data:')) {
      final commaIdx = sourceRef.indexOf(',');
      if (commaIdx > 0 && commaIdx + 1 < sourceRef.length) {
        return base64Decode(sourceRef.substring(commaIdx + 1));
      }
      return null;
    }
    final file = File(sourceRef);
    if (await file.exists()) {
      return await file.readAsBytes();
    }
    return null;
  } catch (_) {
    return null;
  }
}

Future<void> deleteWhiteboardImageRefImpl(String sourceRef) async {
  try {
    if (sourceRef.startsWith('file:')) {
      final file = File(sourceRef.substring(5));
      if (await file.exists()) {
        await file.delete();
      }
    }
  } catch (_) {}
}
