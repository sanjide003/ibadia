import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../core/config/app_branding.dart';
import '../providers/quran_providers.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/web_pwa_widgets.dart';

enum _VideoAspectMode { fit, fill, stretch, r16x9, r4x3 }

class _SubtitleCue {
  final Duration start;
  final Duration end;
  final String text;
  const _SubtitleCue(this.start, this.end, this.text);
}

List<_SubtitleCue> _parseSrtOrVtt(String raw) {
  final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final blocks = normalized.split(RegExp(r'\n{2,}'));
  final cues = <_SubtitleCue>[];
  final timeRe = RegExp(
    r'(\d{1,2}:)?(\d{2}):(\d{2})[.,](\d{3})\s*-->\s*(\d{1,2}:)?(\d{2}):(\d{2})[.,](\d{3})',
  );
  Duration toDur(String? h, String m, String s, String ms) {
    final hh = h == null ? 0 : int.tryParse(h.replaceAll(':', '')) ?? 0;
    return Duration(
      hours: hh,
      minutes: int.tryParse(m) ?? 0,
      seconds: int.tryParse(s) ?? 0,
      milliseconds: int.tryParse(ms) ?? 0,
    );
  }

  for (final block in blocks) {
    final lines = block.trim().split('\n');
    final idx = lines.indexWhere((l) => timeRe.hasMatch(l));
    if (idx < 0) continue;
    final m = timeRe.firstMatch(lines[idx]);
    if (m == null) continue;
    final start = toDur(m.group(1), m.group(2)!, m.group(3)!, m.group(4)!);
    final end = toDur(m.group(5), m.group(6)!, m.group(7)!, m.group(8)!);
    final text = lines
        .sublist(idx + 1)
        .join('\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .trim();
    if (text.isNotEmpty) cues.add(_SubtitleCue(start, end, text));
  }
  return cues;
}

/// MX Player / VLC-inspired Pro Video Player:
/// Vertical swipe gestures (Brightness / Volume), horizontal fine seek,
/// double-tap ±10s, Screen Lock, Aspect Ratio modes, Speed 0.25×–3×,
/// A–B Loop, .srt/.vtt Subtitles, Bookmarks, Playlist Next/Prev, Frame Capture PNG.
class VideoPlayerScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final List<MediaLibraryItem>? playlist;

  const VideoPlayerScreen({
    super.key,
    required this.item,
    this.playlist,
  });

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen> {
  static const List<double> _speeds = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0];

  late MediaLibraryItem _currentItem;
  late List<MediaLibraryItem> _queue;
  int _queueIndex = 0;

  VideoPlayerController? _controller;
  String? _webObjectUrl;
  bool _loading = true;
  String? _error;
  bool _showControls = true;
  bool _locked = false;
  bool _fullscreen = false;
  bool _muted = false;
  double _speed = 1.0;
  _VideoAspectMode _aspectMode = _VideoAspectMode.fit;

  // Gestures HUD state
  double _brightness = 0.6;
  double _volume = 0.8;
  bool _brightnessAdjusted = false;
  String? _hudLabel;
  IconData? _hudIcon;
  double? _hudProgress;
  Timer? _hudTimer;
  String? _doubleTapBadge;
  Duration? _seekDragTarget;
  bool _isDraggingH = false;
  bool _isDraggingVLeft = false;
  bool _isDraggingVRight = false;

  // A-B Loop, Subtitles & Bookmarks
  Duration? _loopA;
  Duration? _loopB;
  List<_SubtitleCue> _subtitles = const [];
  final List<Duration> _bookmarks = [];

  Timer? _hideTimer;
  Timer? _saveTimer;
  MediaItemMeta _meta = const MediaItemMeta();

  @override
  void initState() {
    super.initState();
    _currentItem = widget.item;
    final incoming = widget.playlist ?? const [];
    _queue = incoming.isNotEmpty ? List<MediaLibraryItem>.from(incoming) : [widget.item];
    _queueIndex = _queue.indexWhere((e) => e.stableKey == _currentItem.stableKey);
    if (_queueIndex < 0) _queueIndex = 0;
    unawaited(_initSystemLevels());
    unawaited(_initPlayer());
  }

  Future<void> _initSystemLevels() async {
    final b = await MediaLibraryBridge.instance.getScreenBrightness();
    final v = await MediaLibraryBridge.instance.getSystemVolume();
    if (!mounted) return;
    setState(() {
      if (b != null) _brightness = b.clamp(0.05, 1.0);
      if (v != null) _volume = v.clamp(0.0, 1.0);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _hudTimer?.cancel();
    _saveCurrentPos();
    _controller?.dispose();
    if (_webObjectUrl != null) {
      MediaLibraryBridge.instance.revokeWebVideoObjectUrl(_webObjectUrl);
    }
    if (_brightnessAdjusted) {
      unawaited(MediaLibraryBridge.instance.setScreenBrightness(null));
    }
    if (_fullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      unawaited(SystemChrome.setPreferredOrientations(const []));
    }
    super.dispose();
  }

  void _saveCurrentPos() {
    final ctrl = _controller;
    if (ctrl != null && ctrl.value.isInitialized) {
      unawaited(
        MediaLibraryService.instance.saveLastVideoPosition(
          _currentItem.stableKey,
          ctrl.value.position.inMilliseconds,
        ),
      );
    }
  }

  Future<void> _switchToIndex(int idx) async {
    if (idx < 0 || idx >= _queue.length) return;
    _saveCurrentPos();
    final oldCtrl = _controller;
    _controller = null;
    oldCtrl?.removeListener(_onPlayerTick);
    await oldCtrl?.dispose();
    if (_webObjectUrl != null) {
      MediaLibraryBridge.instance.revokeWebVideoObjectUrl(_webObjectUrl);
      _webObjectUrl = null;
    }
    setState(() {
      _queueIndex = idx;
      _currentItem = _queue[idx];
      _loading = true;
      _error = null;
      _loopA = null;
      _loopB = null;
      _subtitles = const [];
      _bookmarks.clear();
    });
    await _initPlayer();
  }

  Future<void> _initPlayer() async {
    try {
      final meta =
          await MediaLibraryService.instance.getMeta(_currentItem.stableKey);
      VideoPlayerController ctrl;
      if (kIsWeb) {
        if (_currentItem.webBytes == null || _currentItem.webBytes!.isEmpty) {
          throw StateError('Video bytes missing on Web.');
        }
        final url = MediaLibraryBridge.instance.createWebVideoObjectUrl(
          Uint8List.fromList(_currentItem.webBytes!),
          _currentItem.mimeType,
        );
        if (url == null) {
          throw StateError('Could not create video stream.');
        }
        _webObjectUrl = url;
        ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
      } else if (_currentItem.path.isNotEmpty &&
          MediaLibraryBridge.instance.localFileExists(_currentItem.path)) {
        ctrl = VideoPlayerController.contentUri(Uri.file(_currentItem.path));
      } else if (_currentItem.contentUri.isNotEmpty) {
        ctrl = VideoPlayerController.contentUri(
          Uri.parse(_currentItem.contentUri),
        );
      } else {
        throw StateError('Video file not found.');
      }

      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      ctrl.addListener(_onPlayerTick);
      await ctrl.setPlaybackSpeed(_speed);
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
      _saveTimer?.cancel();
      _saveTimer = Timer.periodic(const Duration(seconds: 6), (_) => _saveCurrentPos());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _onPlayerTick() {
    final ctrl = _controller;
    if (!mounted || ctrl == null || !ctrl.value.isInitialized) return;
    if (_loopA != null && _loopB != null && _loopB! > _loopA!) {
      if (ctrl.value.position >= _loopB!) {
        unawaited(ctrl.seekTo(_loopA!));
      }
    }
    setState(() {});
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_controller?.value.isPlaying == true) {
      _hideTimer = Timer(const Duration(seconds: 4), () {
        if (mounted && !_locked) setState(() => _showControls = false);
      });
    }
  }

  void _flashHud(String label, IconData icon, {double? progress}) {
    _hudTimer?.cancel();
    setState(() {
      _hudLabel = label;
      _hudIcon = icon;
      _hudProgress = progress;
    });
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) {
        setState(() {
          _hudLabel = null;
          _hudIcon = null;
          _hudProgress = null;
        });
      }
    });
  }

  Future<void> _seekRelative(int seconds) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final dur = ctrl.value.duration;
    final target = ctrl.value.position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > dur ? dur : target);
    await ctrl.seekTo(clamped);
    setState(() => _doubleTapBadge = seconds > 0 ? '+${seconds}s' : '${seconds}s');
    Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _doubleTapBadge = null);
    });
    _scheduleHide();
  }

  Future<void> _toggleFullscreen() async {
    setState(() => _fullscreen = !_fullscreen);
    if (_fullscreen) {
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

  Future<void> _loadSubtitles() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'vtt', 'txt'],
        withData: true,
      );
      if (res == null || res.files.isEmpty) return;
      final bytes = res.files.first.bytes;
      String? raw;
      if (bytes != null) {
        raw = utf8.decode(bytes, allowMalformed: true);
      } else if (res.files.first.path != null) {
        final fBytes = await MediaLibraryBridge.instance
            .readFileBytes(filePath: res.files.first.path);
        if (fBytes != null) raw = utf8.decode(fBytes, allowMalformed: true);
      }
      if (raw != null && mounted) {
        final cues = _parseSrtOrVtt(raw);
        setState(() => _subtitles = cues);
        final t = ref.read(stringsProvider);
        showTopForegroundNotice(
          context,
          message: '${t.proSubtitle}: ${cues.length}',
          textDirection: t.textDirection,
        );
      }
    } catch (_) {}
  }

  String _activeSubtitle(Duration pos) {
    for (final c in _subtitles) {
      if (pos >= c.start && pos <= c.end) return c.text;
    }
    return '';
  }

  void _cycleAspect() {
    final values = _VideoAspectMode.values;
    setState(() {
      _aspectMode = values[(_aspectMode.index + 1) % values.length];
    });
    final label = switch (_aspectMode) {
      _VideoAspectMode.fit => 'Fit',
      _VideoAspectMode.fill => 'Fill',
      _VideoAspectMode.stretch => 'Stretch',
      _VideoAspectMode.r16x9 => '16:9',
      _VideoAspectMode.r4x3 => '4:3',
    };
    _flashHud(label, Icons.aspect_ratio_rounded);
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  Widget _buildVideoSurface(VideoPlayerController ctrl) {
    final nat = ctrl.value.aspectRatio > 0 ? ctrl.value.aspectRatio : 16 / 9;
    switch (_aspectMode) {
      case _VideoAspectMode.fit:
        return Center(child: AspectRatio(aspectRatio: nat, child: VideoPlayer(ctrl)));
      case _VideoAspectMode.r16x9:
        return Center(child: AspectRatio(aspectRatio: 16 / 9, child: VideoPlayer(ctrl)));
      case _VideoAspectMode.r4x3:
        return Center(child: AspectRatio(aspectRatio: 4 / 3, child: VideoPlayer(ctrl)));
      case _VideoAspectMode.stretch:
        return SizedBox.expand(child: VideoPlayer(ctrl));
      case _VideoAspectMode.fill:
        return SizedBox.expand(
          child: FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: ctrl.value.size.width > 0 ? ctrl.value.size.width : 1280,
              height: ctrl.value.size.height > 0 ? ctrl.value.size.height : 720,
              child: VideoPlayer(ctrl),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final ctrl = _controller;
    final pos = ctrl?.value.position ?? Duration.zero;
    final dur = ctrl?.value.duration ?? Duration.zero;
    final sub = _activeSubtitle(pos);
    final size = MediaQuery.sizeOf(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: Colors.white))
            : _error != null || ctrl == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              color: Colors.white70, size: 48),
                          const SizedBox(height: 12),
                          Text(
                            t.mediaOpenError,
                            style: const TextStyle(color: Colors.white),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.arrow_back_rounded,
                                color: Colors.white),
                            label: Text(t.closeLabel,
                                style: const TextStyle(color: Colors.white)),
                          ),
                        ],
                      ),
                    ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      // Video surface
                      _buildVideoSurface(ctrl),

                      // Gesture detector layer (disabled when locked)
                      if (!_locked)
                        GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: () {
                            setState(() => _showControls = !_showControls);
                            if (_showControls) _scheduleHide();
                          },
                          onDoubleTapDown: (d) {
                            final right = d.localPosition.dx > size.width / 2;
                            unawaited(_seekRelative(right ? 10 : -10));
                          },
                          onHorizontalDragStart: (_) {
                            _isDraggingH = true;
                            _seekDragTarget = pos;
                          },
                          onHorizontalDragUpdate: (d) {
                            if (!_isDraggingH || dur.inMilliseconds <= 0) return;
                            final deltaSec = d.delta.dx * 0.25;
                            final nextMs = ((_seekDragTarget?.inMilliseconds ??
                                        pos.inMilliseconds) +
                                    (deltaSec * 1000).round())
                                .clamp(0, dur.inMilliseconds);
                            _seekDragTarget = Duration(milliseconds: nextMs);
                            _flashHud(
                              _fmt(_seekDragTarget!),
                              Icons.fast_forward_rounded,
                              progress: nextMs / dur.inMilliseconds,
                            );
                          },
                          onHorizontalDragEnd: (_) {
                            _isDraggingH = false;
                            if (_seekDragTarget != null) {
                              unawaited(ctrl.seekTo(_seekDragTarget!));
                              _seekDragTarget = null;
                            }
                          },
                          onVerticalDragStart: (d) {
                            if (d.localPosition.dx < size.width / 2) {
                              _isDraggingVLeft = true;
                            } else {
                              _isDraggingVRight = true;
                            }
                          },
                          onVerticalDragUpdate: (d) {
                            final delta = -d.delta.dy / 220.0;
                            if (_isDraggingVLeft) {
                              _brightness = (_brightness + delta).clamp(0.03, 1.0);
                              _brightnessAdjusted = true;
                              unawaited(MediaLibraryBridge.instance
                                  .setScreenBrightness(_brightness));
                              _flashHud(
                                '${(_brightness * 100).round()}%',
                                Icons.brightness_6_rounded,
                                progress: _brightness,
                              );
                            } else if (_isDraggingVRight) {
                              _volume = (_volume + delta).clamp(0.0, 1.0);
                              unawaited(MediaLibraryBridge.instance
                                  .setSystemVolume(_volume));
                              unawaited(ctrl.setVolume(_volume));
                              _muted = _volume <= 0.01;
                              _flashHud(
                                '${(_volume * 100).round()}%',
                                _muted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                progress: _volume,
                              );
                            }
                          },
                          onVerticalDragEnd: (_) {
                            _isDraggingVLeft = false;
                            _isDraggingVRight = false;
                          },
                        ),

                      // Subtitle overlay
                      if (sub.isNotEmpty)
                        Positioned(
                          left: 20,
                          right: 20,
                          bottom: _showControls && !_locked ? 110 : 28,
                          child: IgnorePointer(
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  sub,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Double tap / Gesture HUD pills
                      if (_doubleTapBadge != null)
                        Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 10),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Text(
                              _doubleTapBadge!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      if (_hudLabel != null)
                        Center(
                          child: Container(
                            width: 150,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.74),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_hudIcon != null)
                                  Icon(_hudIcon, color: Colors.white, size: 28),
                                const SizedBox(height: 6),
                                Text(
                                  _hudLabel!,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (_hudProgress != null) ...[
                                  const SizedBox(height: 8),
                                  LinearProgressIndicator(
                                    value: _hudProgress!.clamp(0.0, 1.0),
                                    backgroundColor: Colors.white24,
                                    color: const Color(0xFF34D399),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),

                      // Lock Screen Only Button
                      if (_locked)
                        Positioned(
                          left: 16,
                          top: 16,
                          child: FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.black.withValues(alpha: 0.7),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => setState(() {
                              _locked = false;
                              _showControls = true;
                            }),
                            icon: const Icon(Icons.lock_open_rounded, size: 18),
                            label: Text(t.proUnlockScreen),
                          ),
                        ),

                      // Full MX/VLC Overlay Controls
                      if (_showControls && !_locked) ...[
                        // Top bar
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 6),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.black87, Colors.transparent],
                              ),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.arrow_back_rounded,
                                      color: Colors.white),
                                  onPressed: () => Navigator.pop(context),
                                ),
                                Expanded(
                                  child: Text(
                                    _currentItem.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14.5,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: t.proSubtitle,
                                  icon: Icon(
                                    Icons.subtitles_rounded,
                                    color: _subtitles.isNotEmpty
                                        ? const Color(0xFF34D399)
                                        : Colors.white,
                                  ),
                                  onPressed: () => unawaited(_loadSubtitles()),
                                ),
                                IconButton(
                                  tooltip: t.anyFileCaptureFrame,
                                  icon: const Icon(Icons.camera_alt_outlined,
                                      color: Colors.white),
                                  onPressed: () async {
                                    final res = await MediaLibraryBridge.instance
                                        .captureVideoFrame(
                                      filePath: _currentItem.path,
                                      contentUri: _currentItem.contentUri,
                                      positionMs: pos.inMilliseconds,
                                      fileName:
                                          'frame_${DateTime.now().millisecondsSinceEpoch}.png',
                                    );
                                    if (mounted) {
                                      showTopForegroundNotice(
                                        context,
                                        message: res.saved
                                            ? t.anyFileFrameSaved
                                            : t.anyFileSaveFailed,
                                        textDirection: t.textDirection,
                                      );
                                    }
                                  },
                                ),
                                IconButton(
                                  tooltip: t.proLockScreen,
                                  icon: const Icon(Icons.lock_outline_rounded,
                                      color: Colors.white),
                                  onPressed: () => setState(() => _locked = true),
                                ),
                                IconButton(
                                  icon: Icon(
                                    _meta.isStarred
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded,
                                    color: _meta.isStarred
                                        ? const Color(0xFFFACC15)
                                        : Colors.white,
                                  ),
                                  onPressed: () async {
                                    final m = await MediaLibraryService.instance
                                        .toggleStar(_currentItem.stableKey);
                                    if (mounted) setState(() => _meta = m);
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Center transport buttons
                        Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_queue.length > 1)
                                IconButton(
                                  iconSize: 34,
                                  icon: const Icon(Icons.skip_previous_rounded,
                                      color: Colors.white),
                                  onPressed: _queueIndex > 0
                                      ? () => unawaited(
                                          _switchToIndex(_queueIndex - 1))
                                      : null,
                                ),
                              IconButton(
                                iconSize: 38,
                                icon: const Icon(Icons.replay_10_rounded,
                                    color: Colors.white),
                                onPressed: () => unawaited(_seekRelative(-10)),
                              ),
                              const SizedBox(width: 10),
                              IconButton.filled(
                                style: IconButton.styleFrom(
                                  backgroundColor:
                                      AppBranding.darkEmerald.withValues(alpha: 0.9),
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(64, 64),
                                ),
                                iconSize: 38,
                                icon: Icon(
                                  ctrl.value.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                                onPressed: () {
                                  if (ctrl.value.isPlaying) {
                                    unawaited(ctrl.pause());
                                  } else {
                                    unawaited(ctrl.play());
                                  }
                                  _scheduleHide();
                                },
                              ),
                              const SizedBox(width: 10),
                              IconButton(
                                iconSize: 38,
                                icon: const Icon(Icons.forward_10_rounded,
                                    color: Colors.white),
                                onPressed: () => unawaited(_seekRelative(10)),
                              ),
                              if (_queue.length > 1)
                                IconButton(
                                  iconSize: 34,
                                  icon: const Icon(Icons.skip_next_rounded,
                                      color: Colors.white),
                                  onPressed: _queueIndex < _queue.length - 1
                                      ? () => unawaited(
                                          _switchToIndex(_queueIndex + 1))
                                      : null,
                                ),
                            ],
                          ),
                        ),

                        // Bottom controls bar
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [Colors.black87, Colors.transparent],
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      _fmt(pos),
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 11.5),
                                    ),
                                    Expanded(
                                      child: Slider(
                                        value: dur.inMilliseconds > 0
                                            ? pos.inMilliseconds
                                                .clamp(0, dur.inMilliseconds)
                                                .toDouble()
                                            : 0.0,
                                        min: 0.0,
                                        max: dur.inMilliseconds > 0
                                            ? dur.inMilliseconds.toDouble()
                                            : 1.0,
                                        activeColor: const Color(0xFF34D399),
                                        inactiveColor: Colors.white30,
                                        onChanged: (v) => unawaited(ctrl.seekTo(
                                            Duration(milliseconds: v.round()))),
                                      ),
                                    ),
                                    Text(
                                      _fmt(dur),
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 11.5),
                                    ),
                                  ],
                                ),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      PopupMenuButton<double>(
                                        tooltip: 'Speed',
                                        onSelected: (sp) {
                                          setState(() => _speed = sp);
                                          unawaited(ctrl.setPlaybackSpeed(sp));
                                        },
                                        itemBuilder: (_) => [
                                          for (final sp in _speeds)
                                            PopupMenuItem(
                                              value: sp,
                                              child: Text('$sp×'),
                                            ),
                                        ],
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 6),
                                          child: Text(
                                            '$_speed×',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        style: TextButton.styleFrom(
                                          foregroundColor: (_loopA != null || _loopB != null)
                                              ? const Color(0xFF34D399)
                                              : Colors.white,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            if (_loopA == null) {
                                              _loopA = pos;
                                            } else if (_loopB == null) {
                                              _loopB = pos > _loopA! ? pos : null;
                                            } else {
                                              _loopA = null;
                                              _loopB = null;
                                            }
                                          });
                                          _flashHud(
                                            _loopA == null
                                                ? 'A–B Off'
                                                : (_loopB == null
                                                    ? 'A: ${_fmt(_loopA!)}'
                                                    : '${_fmt(_loopA!)}–${_fmt(_loopB!)}'),
                                            Icons.repeat_rounded,
                                          );
                                        },
                                        icon: const Icon(Icons.repeat_rounded, size: 17),
                                        label: Text(
                                          _loopA == null
                                              ? t.proABLoop
                                              : (_loopB == null ? 'A*' : 'A–B'),
                                          style: const TextStyle(fontSize: 11.5),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: t.proBookmark,
                                        icon: const Icon(Icons.bookmark_add_outlined,
                                            color: Colors.white, size: 20),
                                        onPressed: () {
                                          setState(() => _bookmarks.add(pos));
                                          _flashHud('★ ${_fmt(pos)}',
                                              Icons.bookmark_added_rounded);
                                        },
                                      ),
                                      IconButton(
                                        tooltip: t.proAspectRatio,
                                        icon: const Icon(Icons.aspect_ratio_rounded,
                                            color: Colors.white, size: 20),
                                        onPressed: _cycleAspect,
                                      ),
                                      IconButton(
                                        icon: Icon(
                                          _muted
                                              ? Icons.volume_off_rounded
                                              : Icons.volume_up_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          setState(() => _muted = !_muted);
                                          unawaited(ctrl.setVolume(
                                              _muted ? 0.0 : _volume));
                                        },
                                      ),
                                      IconButton(
                                        icon: Icon(
                                          _fullscreen
                                              ? Icons.fullscreen_exit_rounded
                                              : Icons.fullscreen_rounded,
                                          color: Colors.white,
                                          size: 22,
                                        ),
                                        onPressed: () =>
                                            unawaited(_toggleFullscreen()),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
      ),
    );
  }
}
