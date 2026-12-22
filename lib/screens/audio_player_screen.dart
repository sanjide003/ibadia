import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/web_pwa_widgets.dart';

/// Full-featured in-app Audio Player for AnyFile (MP3, M4A, WAV, OGG, FLAC, AAC, OPUS).
class AudioPlayerScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;

  const AudioPlayerScreen({
    super.key,
    required this.item,
    this.initialMeta = const MediaItemMeta(),
  });

  @override
  ConsumerState<AudioPlayerScreen> createState() => _AudioPlayerScreenState();
}

class _AudioPlayerScreenState extends ConsumerState<AudioPlayerScreen> {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;

  late MediaItemMeta _meta;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  bool _loading = true;
  bool _error = false;
  bool _looping = false;
  double _speed = 1.0;
  String? _webBlobUrl;
  int _lastPersistSec = -1;

  static const List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  void initState() {
    super.initState();
    _meta = widget.initialMeta;
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    try {
      _posSub = _player.onPositionChanged.listen((d) {
        if (!mounted) return;
        setState(() => _position = d);
        if (d.inSeconds > 0 &&
            d.inSeconds % 5 == 0 &&
            d.inSeconds != _lastPersistSec) {
          _lastPersistSec = d.inSeconds;
          unawaited(
            MediaLibraryService.instance.saveLastAudioPosition(
              widget.item.stableKey,
              d.inMilliseconds,
            ),
          );
        }
      });
      _durSub = _player.onDurationChanged.listen((d) {
        if (!mounted) return;
        setState(() => _duration = d);
      });
      _stateSub = _player.onPlayerStateChanged.listen((s) {
        if (!mounted) return;
        setState(() => _isPlaying = s == PlayerState.playing);
      });

      Source src;
      if (kIsWeb) {
        if (widget.item.webBytes == null || widget.item.webBytes!.isEmpty) {
          throw StateError('Missing audio bytes on Web');
        }
        _webBlobUrl = MediaLibraryBridge.instance.createWebVideoObjectUrl(
          Uint8List.fromList(widget.item.webBytes!),
          widget.item.mimeType.isNotEmpty ? widget.item.mimeType : 'audio/mpeg',
        );
        if (_webBlobUrl == null) {
          src = BytesSource(Uint8List.fromList(widget.item.webBytes!));
        } else {
          src = UrlSource(_webBlobUrl!);
        }
      } else if (widget.item.path.isNotEmpty &&
          MediaLibraryBridge.instance.localFileExists(widget.item.path)) {
        src = DeviceFileSource(widget.item.path);
      } else if (widget.item.contentUri.isNotEmpty) {
        src = UrlSource(widget.item.contentUri);
      } else {
        throw StateError('Audio file not found');
      }

      await _player.setSource(src);
      final resumeMs = _meta.lastAudioPositionMs;
      if (resumeMs > 1500) {
        await _player.seek(Duration(milliseconds: resumeMs));
      }
      await _player.resume();
      if (mounted) setState(() => _loading = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  @override
  void dispose() {
    unawaited(
      MediaLibraryService.instance.saveLastAudioPosition(
        widget.item.stableKey,
        _position.inMilliseconds,
      ),
    );
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _player.dispose();
    if (_webBlobUrl != null) {
      MediaLibraryBridge.instance.revokeWebVideoObjectUrl(_webBlobUrl);
    }
    super.dispose();
  }

  String _fmt(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String get _displayTitle =>
      _meta.customTitle?.trim().isNotEmpty == true
          ? _meta.customTitle!.trim()
          : widget.item.name;

  Future<void> _seekBy(int deltaSeconds) async {
    final maxMs = _duration.inMilliseconds > 0 ? _duration.inMilliseconds : 0;
    final targetMs =
        (_position.inMilliseconds + deltaSeconds * 1000).clamp(0, maxMs);
    await _player.seek(Duration(milliseconds: targetMs));
  }

  Future<void> _toggleLoop() async {
    final next = !_looping;
    await _player.setReleaseMode(next ? ReleaseMode.loop : ReleaseMode.stop);
    if (mounted) setState(() => _looping = next);
  }

  Future<void> _setSpeed(double s) async {
    await _player.setPlaybackRate(s);
    if (mounted) setState(() => _speed = s);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppStrings(ref.watch(languageProvider));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final accent = MediaFormatMeta.accent(MediaKind.audio);
    final headerBg = AppBranding.headerColor(isDark: isDark);

    final maxMs = _duration.inMilliseconds.toDouble();
    final curMs =
        _position.inMilliseconds.toDouble().clamp(0.0, maxMs > 0 ? maxMs : 1.0);

    return Directionality(
      textDirection: t.textDirection,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: headerBg,
          foregroundColor: Colors.white,
          title: Text(
            _displayTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          actions: [
            IconButton(
              icon: Icon(
                _meta.isStarred
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
                color: _meta.isStarred ? const Color(0xFFFACC15) : Colors.white,
              ),
              tooltip: _meta.isStarred ? t.mediaUnstarLabel : t.mediaStarLabel,
              onPressed: () async {
                final updated = await MediaLibraryService.instance
                    .toggleStar(widget.item.stableKey);
                if (mounted) setState(() => _meta = updated);
              },
            ),
            IconButton(
              icon: const Icon(Icons.folder_outlined),
              tooltip: t.mediaAddToFolder,
              onPressed: () async {
                final updated = await showAssignMediaFoldersDialog(
                  context,
                  strings: t,
                  itemKey: widget.item.stableKey,
                  initialFolderIds: _meta.folderIds,
                );
                if (updated != null && mounted) {
                  setState(() => _meta = _meta.copyWith(folderIds: updated));
                }
              },
            ),
            IconButton(
              icon: const Icon(Icons.share_rounded),
              tooltip: t.share,
              onPressed: () =>
                  shareMediaItem(widget.item, displayTitle: _displayTitle),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.audio_file_rounded,
                              size: 56, color: accent.withValues(alpha: 0.7)),
                          const SizedBox(height: 12),
                          Text(
                            t.mediaOpenError,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (!kIsWeb) ...[
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              onPressed: () async {
                                final ok = await MediaLibraryBridge.instance
                                    .openExternalApp(
                                  filePath: widget.item.path,
                                  contentUri: widget.item.contentUri,
                                  mimeType: widget.item.mimeType,
                                );
                                if (!ok && context.mounted) {
                                  showTopForegroundNotice(
                                    context,
                                    message: t.mediaOpenError,
                                    textDirection: t.textDirection,
                                  );
                                }
                              },
                              icon: const Icon(Icons.open_in_new_rounded),
                              label: Text(t.anyFileOpenExternal),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 20,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 176,
                            height: 176,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  accent,
                                  accent.withValues(alpha: 0.65),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(36),
                              boxShadow: [
                                BoxShadow(
                                  color: accent.withValues(alpha: 0.35),
                                  blurRadius: 28,
                                  offset: const Offset(0, 12),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.graphic_eq_rounded,
                              size: 84,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 28),
                          Text(
                            _displayTitle,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${widget.item.effectiveExtension.toUpperCase()} • ${widget.item.formattedSize}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 28),
                          Slider(
                            value: curMs,
                            min: 0.0,
                            max: maxMs > 0 ? maxMs : 1.0,
                            activeColor: accent,
                            onChanged: (v) async {
                              await _player
                                  .seek(Duration(milliseconds: v.round()));
                            },
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _fmt(_position),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  _fmt(_duration),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                iconSize: 28,
                                color: _looping ? accent : cs.onSurfaceVariant,
                                tooltip: t.anyFileLoopLabel,
                                icon: Icon(
                                  _looping
                                      ? Icons.repeat_one_rounded
                                      : Icons.repeat_rounded,
                                ),
                                onPressed: _toggleLoop,
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                iconSize: 38,
                                icon: const Icon(Icons.replay_10_rounded),
                                onPressed: () => _seekBy(-10),
                              ),
                              const SizedBox(width: 10),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  shape: const CircleBorder(),
                                  padding: const EdgeInsets.all(20),
                                  backgroundColor: accent,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () async {
                                  if (_isPlaying) {
                                    await _player.pause();
                                  } else {
                                    await _player.resume();
                                  }
                                },
                                child: Icon(
                                  _isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 40,
                                ),
                              ),
                              const SizedBox(width: 10),
                              IconButton(
                                iconSize: 38,
                                icon: const Icon(Icons.forward_10_rounded),
                                onPressed: () => _seekBy(10),
                              ),
                              const SizedBox(width: 8),
                              PopupMenuButton<double>(
                                tooltip: t.mediaSpeedLabel,
                                initialValue: _speed,
                                onSelected: _setSpeed,
                                itemBuilder: (_) => _speeds
                                    .map(
                                      (s) => PopupMenuItem<double>(
                                        value: s,
                                        child: Text('$s×'),
                                      ),
                                    )
                                    .toList(),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: cs.outlineVariant,
                                    ),
                                  ),
                                  child: Text(
                                    '$_speed×',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: cs.onSurface,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
      ),
    );
  }
}
