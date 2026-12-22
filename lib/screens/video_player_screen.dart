import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/web_pwa_widgets.dart';

/// Built-in Video Player with Ibadia-styled overlay controls:
/// Play/Pause, ±10s skip, seekbar, speed selector, mute, fullscreen,
/// auto-resume, Star, Folders, Rename, and Share.
class VideoPlayerScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;

  const VideoPlayerScreen({super.key, required this.item});

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen> {
  static const List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  VideoPlayerController? _controller;
  String? _webObjectUrl;
  bool _loading = true;
  String? _error;
  bool _showControls = true;
  bool _fullscreen = false;
  bool _muted = false;
  double _speed = 1.0;
  Timer? _hideTimer;
  Timer? _saveTimer;
  MediaItemMeta _meta = const MediaItemMeta();

  @override
  void initState() {
    super.initState();
    unawaited(_initPlayer());
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    final ctrl = _controller;
    if (ctrl != null && ctrl.value.isInitialized) {
      unawaited(
        MediaLibraryService.instance.saveLastVideoPosition(
          widget.item.stableKey,
          ctrl.value.position.inMilliseconds,
        ),
      );
    }
    ctrl?.dispose();
    if (_webObjectUrl != null) {
      MediaLibraryBridge.instance.revokeWebVideoObjectUrl(_webObjectUrl);
    }
    if (_fullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
    super.dispose();
  }

  Future<void> _initPlayer() async {
    try {
      final meta =
          await MediaLibraryService.instance.getMeta(widget.item.stableKey);
      VideoPlayerController ctrl;
      if (kIsWeb) {
        if (widget.item.webBytes == null || widget.item.webBytes!.isEmpty) {
          throw StateError('Video bytes missing on Web.');
        }
        final url = MediaLibraryBridge.instance.createWebVideoObjectUrl(
          Uint8List.fromList(widget.item.webBytes!),
          widget.item.mimeType,
        );
        if (url == null) {
          throw StateError('Could not create video stream.');
        }
        _webObjectUrl = url;
        ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
      } else if (widget.item.path.isNotEmpty &&
          MediaLibraryBridge.instance.localFileExists(widget.item.path)) {
        ctrl = VideoPlayerController.contentUri(
          Uri.file(widget.item.path),
        );
      } else if (widget.item.contentUri.isNotEmpty) {
        ctrl = VideoPlayerController.contentUri(
          Uri.parse(widget.item.contentUri),
        );
      } else {
        throw StateError('Video file not found.');
      }

      await ctrl.initialize();
      if (!mounted) {
        ctrl.dispose();
        return;
      }
      ctrl.addListener(_onPlayerTick);
      if (meta.lastVideoPositionMs > 1500 &&
          meta.lastVideoPositionMs < ctrl.value.duration.inMilliseconds - 2000) {
        await ctrl.seekTo(Duration(milliseconds: meta.lastVideoPositionMs));
      }
      await ctrl.play();
      setState(() {
        _meta = meta;
        _controller = ctrl;
        _loading = false;
      });
      _scheduleHide();
      _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        final c = _controller;
        if (c != null && c.value.isInitialized && c.value.isPlaying) {
          unawaited(
            MediaLibraryService.instance.saveLastVideoPosition(
              widget.item.stableKey,
              c.value.position.inMilliseconds,
            ),
          );
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _onPlayerTick() {
    if (mounted) setState(() {});
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && (_controller?.value.isPlaying ?? false)) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHide();
  }

  void _togglePlayPause() {
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      c.pause();
      _hideTimer?.cancel();
      setState(() => _showControls = true);
    } else {
      c.play();
      _scheduleHide();
    }
  }

  void _seekBy(int deltaSeconds) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final target = c.value.position + Duration(seconds: deltaSeconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > c.value.duration ? c.value.duration : target);
    unawaited(c.seekTo(clamped));
    _scheduleHide();
  }

  void _toggleMute() {
    final c = _controller;
    if (c == null) return;
    setState(() => _muted = !_muted);
    unawaited(c.setVolume(_muted ? 0.0 : 1.0));
  }

  void _cycleSpeed() {
    final c = _controller;
    if (c == null) return;
    final idx = _speeds.indexOf(_speed);
    final next = _speeds[(idx + 1) % _speeds.length];
    setState(() => _speed = next);
    unawaited(c.setPlaybackSpeed(next));
    _scheduleHide();
  }

  Future<void> _toggleFullscreen() async {
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    if (kIsWeb) return;
    if (next) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(const []);
    }
  }

  String _formatDur(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String get _displayTitle {
    final custom = _meta.customTitle;
    return (custom != null && custom.trim().isNotEmpty)
        ? custom.trim()
        : widget.item.name;
  }

  Future<void> _toggleStar() async {
    final next =
        await MediaLibraryService.instance.toggleStar(widget.item.stableKey);
    if (!mounted) return;
    setState(() => _meta = next);
  }

  Future<void> _captureFrame(AppStrings t) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || kIsWeb) return;
    final posMs = c.value.position.inMilliseconds;
    final stem = widget.item.name.contains('.')
        ? widget.item.name.substring(0, widget.item.name.lastIndexOf('.'))
        : widget.item.name;
    final res = await MediaLibraryBridge.instance.captureVideoFrame(
      filePath: widget.item.path,
      contentUri: widget.item.contentUri,
      positionMs: posMs,
      fileName: '${stem}_${posMs ~/ 1000}s.png',
    );
    if (!mounted) return;
    showTopForegroundNotice(
      context,
      message: res.saved ? t.anyFileFrameSaved : t.anyFileSaveFailed,
      textDirection: t.textDirection,
      icon: res.saved ? Icons.photo_camera_rounded : Icons.error_outline_rounded,
    );
  }

  Future<void> _rename(AppStrings t) async {
    final name = await showMediaRenameDialog(
      context,
      strings: t,
      title: t.mediaRenameFile,
      currentName: _displayTitle,
    );
    if (name == null) return;
    final next = await MediaLibraryService.instance
        .setCustomTitle(widget.item.stableKey, name);
    if (!mounted) return;
    setState(() => _meta = next);
  }

  Future<void> _assignFolders(AppStrings t) async {
    final updated = await showAssignMediaFoldersDialog(
      context,
      strings: t,
      itemKey: widget.item.stableKey,
      initialFolderIds: _meta.folderIds,
    );
    if (updated == null || !mounted) return;
    setState(() => _meta = _meta.copyWith(folderIds: updated));
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final headerBg = AppBranding.headerColor(isDark: true);
    final c = _controller;

    return Directionality(
      textDirection: t.textDirection,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Video surface
              Center(
                child: _loading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : _error != null
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.videocam_off_rounded,
                                  size: 48,
                                  color: Colors.white70,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  t.mediaOpenError,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : (c != null && c.value.isInitialized)
                            ? AspectRatio(
                                aspectRatio: c.value.aspectRatio > 0
                                    ? c.value.aspectRatio
                                    : 16 / 9,
                                child: VideoPlayer(c),
                              )
                            : const SizedBox.shrink(),
              ),

              // Top overlay bar
              if (_showControls)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: EdgeInsets.only(
                      top: MediaQuery.paddingOf(context).top + 4,
                      left: 4,
                      right: 4,
                      bottom: 12,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xD9000000), Colors.transparent],
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          color: Colors.white,
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => unawaited(_rename(t)),
                            child: Text(
                              _displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          color: _meta.isStarred
                              ? const Color(0xFFFACC15)
                              : Colors.white,
                          icon: Icon(
                            _meta.isStarred
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                          ),
                          onPressed: () => unawaited(_toggleStar()),
                        ),
                        if (!kIsWeb)
                          IconButton(
                            color: Colors.white,
                            tooltip: t.anyFileCaptureFrame,
                            icon: const Icon(Icons.photo_camera_outlined),
                            onPressed: () => unawaited(_captureFrame(t)),
                          ),
                        IconButton(
                          color: Colors.white,
                          icon: const Icon(Icons.folder_outlined),
                          onPressed: () => unawaited(_assignFolders(t)),
                        ),
                        IconButton(
                          color: Colors.white,
                          icon: const Icon(Icons.share_rounded),
                          onPressed: () => unawaited(
                            shareMediaItem(
                              widget.item,
                              displayTitle: _displayTitle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // Center play/pause & ±10s
              if (_showControls && c != null && c.value.isInitialized)
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          foregroundColor: Colors.white,
                        ),
                        iconSize: 30,
                        icon: const Icon(Icons.replay_10_rounded),
                        onPressed: () => _seekBy(-10),
                      ),
                      const SizedBox(width: 24),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: headerBg.withValues(alpha: 0.9),
                          foregroundColor: Colors.white,
                        ),
                        iconSize: 44,
                        icon: Icon(
                          c.value.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                        onPressed: _togglePlayPause,
                      ),
                      const SizedBox(width: 24),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          foregroundColor: Colors.white,
                        ),
                        iconSize: 30,
                        icon: const Icon(Icons.forward_10_rounded),
                        onPressed: () => _seekBy(10),
                      ),
                    ],
                  ),
                ),

              // Bottom seekbar & controls
              if (_showControls && c != null && c.value.isInitialized)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: EdgeInsets.only(
                      left: 12,
                      right: 12,
                      top: 10,
                      bottom: MediaQuery.paddingOf(context).bottom + 10,
                    ),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [Color(0xE6000000), Colors.transparent],
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Text(
                              _formatDur(c.value.position),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 7,
                                  ),
                                  trackHeight: 3.5,
                                ),
                                child: Slider(
                                  activeColor: const Color(0xFF34D399),
                                  inactiveColor: Colors.white24,
                                  value: c.value.position.inMilliseconds
                                      .clamp(0, c.value.duration.inMilliseconds)
                                      .toDouble(),
                                  min: 0,
                                  max: (c.value.duration.inMilliseconds > 0
                                          ? c.value.duration.inMilliseconds
                                          : 1)
                                      .toDouble(),
                                  onChanged: (v) {
                                    unawaited(
                                      c.seekTo(
                                        Duration(milliseconds: v.round()),
                                      ),
                                    );
                                    _scheduleHide();
                                  },
                                ),
                              ),
                            ),
                            Text(
                              _formatDur(c.value.duration),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 32),
                              ),
                              onPressed: _cycleSpeed,
                              child: Text(
                                '$_speed×',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            IconButton(
                              color: Colors.white,
                              icon: Icon(
                                _muted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                              ),
                              onPressed: _toggleMute,
                            ),
                            const Spacer(),
                            IconButton(
                              color: Colors.white,
                              icon: Icon(
                                _fullscreen
                                    ? Icons.fullscreen_exit_rounded
                                    : Icons.fullscreen_rounded,
                              ),
                              onPressed: () => unawaited(_toggleFullscreen()),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
