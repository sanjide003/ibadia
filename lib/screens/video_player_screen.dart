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

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen>
    with WidgetsBindingObserver {
  static const List<double> _speeds = [
    0.10,
    0.25,
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
    2.5,
    3.0,
    3.5,
    4.0,
  ];
  static const List<double> _holdSpeedStops = [
    0.10,
    0.25,
    0.50,
    0.75,
    1.00,
    1.25,
    1.50,
    1.75,
    2.00,
    2.50,
    3.00,
    3.50,
    4.00,
  ];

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

  // PiP & Background Audio-Only state
  bool _inPipMode = false;
  bool _bgAudioActive = false;

  // Press-and-hold speed rail (0.10x - 4.0x, remembered in Hive; resets to 1.0x on lift)
  double _holdSpeed = 2.0;
  bool _isHoldSpeedActive = false;
  int _holdStartStopIdx = 8; // default 2.0x

  // Gestures HUD state
  double _brightness = 0.6;
  double _volume = 0.8;
  bool _brightnessAdjusted = false;
  String? _hudLabel;
  IconData? _hudIcon;
  double? _hudProgress;
  Timer? _hudTimer;
  String? _doubleTapBadge;
  Timer? _doubleTapTimer;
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
    WidgetsBinding.instance.addObserver(this);
    _currentItem = widget.item;
    final incoming = widget.playlist ?? const [];
    _queue = incoming.isNotEmpty
        ? List<MediaLibraryItem>.from(incoming)
        : [widget.item];
    _queueIndex =
        _queue.indexWhere((e) => e.stableKey == _currentItem.stableKey);
    if (_queueIndex < 0) _queueIndex = 0;
    MediaLibraryBridge.instance.setOnPipModeChangedHandler((inPip) {
      if (!mounted) return;
      setState(() => _inPipMode = inPip);
    });
    unawaited(_initPrefsAndLevels());
    unawaited(_initPlayer());
  }

  Future<void> _initPrefsAndLevels() async {
    final savedHold = await MediaLibraryService.instance.loadVideoHoldSpeed();
    final b = await MediaLibraryBridge.instance.getScreenBrightness();
    final v = await MediaLibraryBridge.instance.getSystemVolume();
    if (!mounted) return;
    setState(() {
      _holdSpeed = savedHold.clamp(0.10, 4.0);
      if (b != null) _brightness = b.clamp(0.05, 1.0);
      if (v != null) _volume = v.clamp(0.0, 1.0);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _bgAudioActive) {
      unawaited(_syncBgAudioOnResume());
    }
  }

  Future<void> _syncBgAudioOnResume() async {
    final st = await MediaLibraryBridge.instance.getVideoBgAudioState();
    final active = st['active'] == true;
    if (!active && mounted && _bgAudioActive) {
      final posMs = (st['positionMs'] is num) ? (st['positionMs'] as num).toInt() : 0;
      setState(() => _bgAudioActive = false);
      final ctrl = _controller;
      if (ctrl != null && ctrl.value.isInitialized && posMs > 0) {
        final durMs = ctrl.value.duration.inMilliseconds;
        if (posMs < durMs) {
          await ctrl.seekTo(Duration(milliseconds: posMs));
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MediaLibraryBridge.instance.setOnPipModeChangedHandler(null);
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _hudTimer?.cancel();
    _doubleTapTimer?.cancel();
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
    }
    unawaited(SystemChrome.setPreferredOrientations(const []));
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
    if (_bgAudioActive) {
      await MediaLibraryBridge.instance.stopVideoBgAudio();
      _bgAudioActive = false;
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
    _doubleTapTimer?.cancel();
    setState(() => _doubleTapBadge = seconds > 0 ? '+${seconds}s' : '${seconds}s');
    _doubleTapTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _doubleTapBadge = null);
    });
    _scheduleHide();
  }

  String _fmtRate(double r) {
    if (r == 0.10 || r == 0.25 || r == 0.75 || r == 1.25 || r == 1.75) {
      return '${r.toStringAsFixed(2)}×';
    }
    final one = r.toStringAsFixed(1);
    return '$one×';
  }

  int _nearestStopIndex(double speed) {
    int best = 0;
    double bestDiff = 999;
    for (int i = 0; i < _holdSpeedStops.length; i++) {
      final d = (_holdSpeedStops[i] - speed).abs();
      if (d < bestDiff) {
        bestDiff = d;
        best = i;
      }
    }
    return best;
  }

  void _onHoldSpeedStart(LongPressStartDetails _) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _bgAudioActive) return;
    _hideTimer?.cancel();
    _holdStartStopIdx = _nearestStopIndex(_holdSpeed);
    final startRate = _holdSpeedStops[_holdStartStopIdx];
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _isHoldSpeedActive = true;
      _holdSpeed = startRate;
      _speed = startRate;
    });
    unawaited(ctrl.setPlaybackSpeed(startRate));
  }

  void _onHoldSpeedMove(LongPressMoveUpdateDetails details) {
    if (!_isHoldSpeedActive) return;
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final stepDelta = (details.localOffsetFromOrigin.dx / 26.0).round();
    final nextIdx =
        (_holdStartStopIdx + stepDelta).clamp(0, _holdSpeedStops.length - 1);
    final nextRate = _holdSpeedStops[nextIdx];
    if ((nextRate - _holdSpeed).abs() > 0.001) {
      unawaited(HapticFeedback.selectionClick());
      setState(() {
        _holdSpeed = nextRate;
        _speed = nextRate;
      });
      unawaited(ctrl.setPlaybackSpeed(nextRate));
    }
  }

  void _onHoldSpeedEnd() {
    if (!_isHoldSpeedActive) return;
    final ctrl = _controller;
    final saved = _holdSpeed;
    // Confirmed user behavior: lift finger resets to normal 1.0x while remembering hold speed.
    setState(() {
      _isHoldSpeedActive = false;
      _speed = 1.0;
    });
    if (ctrl != null && ctrl.value.isInitialized) {
      unawaited(ctrl.setPlaybackSpeed(1.0));
    }
    unawaited(MediaLibraryService.instance.saveVideoHoldSpeed(saved));
    final t = ref.read(stringsProvider);
    _flashHud(t.vidHoldSpeedSaved(_fmtRate(saved)), Icons.speed_rounded);
    _scheduleHide();
  }

  Future<void> _enterPip() async {
    final ctrl = _controller;
    final w = (ctrl != null && ctrl.value.size.width > 0)
        ? ctrl.value.size.width
        : 16.0;
    final h = (ctrl != null && ctrl.value.size.height > 0)
        ? ctrl.value.size.height
        : 9.0;
    final ok = await MediaLibraryBridge.instance.enterPipMode(
      aspectW: w,
      aspectH: h,
    );
    if (!ok && mounted) {
      final t = ref.read(stringsProvider);
      _flashHud(t.vidPipUnsupported, Icons.picture_in_picture_alt_rounded);
    }
  }

  Future<void> _startBackgroundAudioOnly() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final t = ref.read(stringsProvider);
    if (kIsWeb) {
      _flashHud(t.vidBgAudioUnsupported, Icons.headphones_rounded);
      return;
    }
    final posMs = ctrl.value.position.inMilliseconds;
    await ctrl.pause();
    final ok = await MediaLibraryBridge.instance.startVideoBgAudio(
      filePath: _currentItem.path.isNotEmpty ? _currentItem.path : null,
      contentUri:
          _currentItem.contentUri.isNotEmpty ? _currentItem.contentUri : null,
      title: _currentItem.name,
      positionMs: posMs,
    );
    if (!mounted) return;
    if (ok) {
      setState(() {
        _bgAudioActive = true;
        _showControls = true;
      });
      _flashHud(t.vidBgAudioActiveNotice, Icons.headphones_rounded);
    } else {
      _flashHud(t.vidBgAudioUnsupported, Icons.headphones_rounded);
    }
  }

  Future<void> _resumeFromBackgroundAudio() async {
    final posMs = await MediaLibraryBridge.instance.stopVideoBgAudio();
    if (!mounted) return;
    setState(() => _bgAudioActive = false);
    final ctrl = _controller;
    if (ctrl != null && ctrl.value.isInitialized) {
      if (posMs > 0 && posMs < ctrl.value.duration.inMilliseconds) {
        await ctrl.seekTo(Duration(milliseconds: posMs));
      }
      await ctrl.play();
    }
    _scheduleHide();
  }

  Future<void> _toggleFullscreen() async {
    final nextFull = !_fullscreen;
    setState(() => _fullscreen = nextFull);
    if (nextFull) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      // Tilt-aware landscape: follow physical left/right rotation seamlessly.
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      // Restore full sensor auto-rotation so tilting works in any direction.
      await SystemChrome.setPreferredOrientations(const []);
    }
  }

  Future<void> _toggleOrientationTilt() async {
    final isLand = MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    if (isLand) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
      // Release lock briefly after settling so device tilt resumes smoothly.
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (mounted && !_fullscreen) {
          unawaited(SystemChrome.setPreferredOrientations(const []));
        }
      });
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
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
    const values = _VideoAspectMode.values;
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
                      // Video surface (pure full-bleed inside Android PiP window)
                      if (_bgAudioActive && !_inPipMode)
                        Container(
                          color: const Color(0xFF0A1713),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 84,
                                    height: 84,
                                    decoration: BoxDecoration(
                                      color: AppBranding.darkEmerald
                                          .withValues(alpha: 0.25),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0xFF34D399)
                                            .withValues(alpha: 0.6),
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.headphones_rounded,
                                      color: Color(0xFF6EE7B7),
                                      size: 40,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    _currentItem.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    t.vidBgAudioActiveNotice,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.72),
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppBranding.darkEmerald,
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: () =>
                                        unawaited(_resumeFromBackgroundAudio()),
                                    icon: const Icon(Icons.videocam_rounded),
                                    label: Text(t.vidBgAudioResumeVideo),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        _buildVideoSurface(ctrl),

                      // Gesture detector layer (disabled when locked, PiP, or audio-only)
                      if (!_locked && !_inPipMode && !_bgAudioActive)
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
                          onLongPressStart: _onHoldSpeedStart,
                          onLongPressMoveUpdate: _onHoldSpeedMove,
                          onLongPressEnd: (_) => _onHoldSpeedEnd(),
                          onLongPressCancel: _onHoldSpeedEnd,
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
                      if (sub.isNotEmpty && !_inPipMode && !_bgAudioActive)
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

                      // Top-anchored Press-and-Hold Speed Rail (0.10x - 4.0x)
                      if (_isHoldSpeedActive && !_inPipMode)
                        Positioned(
                          top: 12,
                          left: 16,
                          right: 16,
                          child: IgnorePointer(
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.84),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: const Color(0xFF34D399)
                                        .withValues(alpha: 0.65),
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.fast_forward_rounded,
                                          color: Color(0xFF34D399),
                                          size: 18,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          _fmtRate(_holdSpeed),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      width: 240,
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          for (final stop in _holdSpeedStops)
                                            Container(
                                              width: (stop - _holdSpeed).abs() <
                                                      0.01
                                                  ? 10
                                                  : 4,
                                              height: (stop - _holdSpeed).abs() <
                                                      0.01
                                                  ? 14
                                                  : 7,
                                              decoration: BoxDecoration(
                                                color: (stop - _holdSpeed)
                                                            .abs() <
                                                        0.01
                                                    ? const Color(0xFF34D399)
                                                    : Colors.white38,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      t.vidHoldSpeedHint,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                      // Top-anchored HUD notices (never covers center Play/Pause buttons!)
                      if (!_inPipMode &&
                          !_isHoldSpeedActive &&
                          (_doubleTapBadge != null || _hudLabel != null))
                        Positioned(
                          top: (_showControls && !_locked) ? 58 : 14,
                          left: 16,
                          right: 16,
                          child: IgnorePointer(
                            child: Center(
                              child: Container(
                                constraints:
                                    const BoxConstraints(maxWidth: 260),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.78),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.16),
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (_hudIcon != null &&
                                            _doubleTapBadge == null) ...[
                                          Icon(
                                            _hudIcon,
                                            color: const Color(0xFF34D399),
                                            size: 18,
                                          ),
                                          const SizedBox(width: 7),
                                        ],
                                        Flexible(
                                          child: Text(
                                            _doubleTapBadge ?? _hudLabel!,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (_hudProgress != null &&
                                        _doubleTapBadge == null) ...[
                                      const SizedBox(height: 6),
                                      SizedBox(
                                        width: 140,
                                        child: LinearProgressIndicator(
                                          value: _hudProgress!.clamp(0.0, 1.0),
                                          backgroundColor: Colors.white24,
                                          color: const Color(0xFF34D399),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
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

                      // Full MX/VLC Overlay Controls (hidden in PiP & Audio-Only)
                      if (_showControls && !_locked && !_inPipMode && !_bgAudioActive) ...[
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
                                    if (context.mounted) {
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
                                  tooltip: t.vidShareLabel,
                                  icon: const Icon(Icons.share_rounded,
                                      color: Colors.white),
                                  onPressed: () => unawaited(
                                    shareMediaItem(
                                      _currentItem,
                                      displayTitle: _currentItem.name,
                                    ),
                                  ),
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
                                        tooltip: t.vidPipLabel,
                                        icon: const Icon(
                                          Icons.picture_in_picture_alt_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        onPressed: () => unawaited(_enterPip()),
                                      ),
                                      IconButton(
                                        tooltip: t.vidBgAudioLabel,
                                        icon: const Icon(
                                          Icons.headphones_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        onPressed: () => unawaited(
                                          _startBackgroundAudioOnly(),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: t.vidRotateToggleLabel,
                                        icon: const Icon(
                                          Icons.screen_rotation_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        onPressed: () => unawaited(
                                          _toggleOrientationTilt(),
                                        ),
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
