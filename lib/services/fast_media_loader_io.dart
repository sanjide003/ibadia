import 'dart:io';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';

Future<Uint8List?> readFastLocalFileBytesImpl(
  String path, {
  int maxBytes = 40 * 1024 * 1024,
}) async {
  if (path.isEmpty) return null;
  try {
    final file = File(path);
    if (!await file.exists()) return null;
    final len = await file.length();
    if (len <= 0 || len > maxBytes) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

VideoPlayerController createFastVideoControllerImpl({
  required String filePath,
  required String contentUri,
}) {
  if (filePath.isNotEmpty) {
    final file = File(filePath);
    if (file.existsSync()) {
      return VideoPlayerController.file(file);
    }
  }
  if (contentUri.isNotEmpty) {
    return VideoPlayerController.contentUri(Uri.parse(contentUri));
  }
  throw StateError('Video file not found.');
}
