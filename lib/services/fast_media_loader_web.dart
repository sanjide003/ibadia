import 'dart:typed_data';

import 'package:video_player/video_player.dart';

Future<Uint8List?> readFastLocalFileBytesImpl(
  String path, {
  int maxBytes = 40 * 1024 * 1024,
}) async =>
    null;

VideoPlayerController createFastVideoControllerImpl({
  required String filePath,
  required String contentUri,
}) {
  throw UnsupportedError('Direct local video files are not supported on Web.');
}
