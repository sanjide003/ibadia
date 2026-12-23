import 'dart:typed_data';

import 'package:video_player/video_player.dart';

import 'fast_media_loader_web.dart'
    if (dart.library.io) 'fast_media_loader_io.dart' as impl;

/// Reads a local file directly via Dart `File.readAsBytes()` on native platforms
/// (bypassing slow MethodChannel copies for large images). Returns `null` on Web
/// or if the path does not exist / exceeds [maxBytes].
Future<Uint8List?> readFastLocalFileBytes(
  String path, {
  int maxBytes = 40 * 1024 * 1024,
}) =>
    impl.readFastLocalFileBytesImpl(path, maxBytes: maxBytes);

/// Creates a [VideoPlayerController] using direct `File` playback on native
/// platforms when [filePath] exists, avoiding slower `contentUri` overhead.
VideoPlayerController createFastVideoController({
  required String filePath,
  required String contentUri,
}) =>
    impl.createFastVideoControllerImpl(
      filePath: filePath,
      contentUri: contentUri,
    );
