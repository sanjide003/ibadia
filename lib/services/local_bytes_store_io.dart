import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'media_library_bridge.dart';

const String _wbMediaPrefix = 'wbmedia:';

Future<String> persistWhiteboardImageBytesImpl({
  required String id,
  required Uint8List bytes,
  String extension = 'png',
}) async {
  final safeExt = extension
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
  final ext = safeExt.isEmpty ? 'png' : safeExt;
  final safeId = id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  final fileName = '$safeId.$ext';

  // Prefer shared Download/Ibadia/Whiteboard/Media/ so images survive uninstall
  // and open identically in both Ibadia and standalone Whiteboard.
  if (Platform.isAndroid) {
    try {
      final sharedPath = await MediaLibraryBridge.instance
          .writeSharedWhiteboardMedia(fileName: fileName, bytes: bytes);
      if (sharedPath != null && sharedPath.isNotEmpty) {
        return '$_wbMediaPrefix$fileName';
      }
    } catch (_) {}
  }

  try {
    final dir = await getApplicationDocumentsDirectory();
    final wbDir = Directory('${dir.path}/whiteboard_images');
    if (!await wbDir.exists()) {
      await wbDir.create(recursive: true);
    }
    final file = File('${wbDir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return 'file:${file.path}';
  } catch (_) {
    final b64 = base64Encode(bytes);
    return 'data:image/png;base64,$b64';
  }
}

Future<Uint8List?> loadWhiteboardImageBytesImpl(String sourceRef) async {
  try {
    if (sourceRef.startsWith(_wbMediaPrefix)) {
      final fileName = sourceRef.substring(_wbMediaPrefix.length);
      if (Platform.isAndroid && fileName.isNotEmpty) {
        final sharedBytes = await MediaLibraryBridge.instance
            .readSharedWhiteboardMedia(fileName);
        if (sharedBytes != null && sharedBytes.isNotEmpty) {
          return sharedBytes;
        }
      }
      // Fallback check in private app dir in case a previous save wrote there.
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/whiteboard_images/$fileName');
      if (await file.exists()) {
        return await file.readAsBytes();
      }
      return null;
    }
    if (sourceRef.startsWith('file:')) {
      final path = sourceRef.substring(5);
      final file = File(path);
      if (await file.exists()) {
        return await file.readAsBytes();
      }
      // Cross-app legacy fallback: look up same basename inside shared media folder.
      if (Platform.isAndroid) {
        final base = path.split('/').last;
        if (base.isNotEmpty) {
          return await MediaLibraryBridge.instance
              .readSharedWhiteboardMedia(base);
        }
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
    if (sourceRef.startsWith(_wbMediaPrefix)) {
      final fileName = sourceRef.substring(_wbMediaPrefix.length);
      if (Platform.isAndroid && fileName.isNotEmpty) {
        await MediaLibraryBridge.instance.deleteSharedWhiteboardMedia(fileName);
      }
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/whiteboard_images/$fileName');
      if (await file.exists()) {
        await file.delete();
      }
      return;
    }
    if (sourceRef.startsWith('file:')) {
      final file = File(sourceRef.substring(5));
      if (await file.exists()) {
        await file.delete();
      }
    }
  } catch (_) {}
}
