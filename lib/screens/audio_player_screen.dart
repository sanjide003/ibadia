import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../providers/quran_providers.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/web_pwa_widgets.dart';

enum _AudioRepeatMode { off, one, all }

/// Poweramp / VLC-inspired Pro Audio Player:
/// Animated EQ visualizer, Queue / Next–Prev, Shuffle, Repeat (Off/One/All),
/// A–B Loop, Sleep Timer (10/15/30/60m), Speed (0.5×–2.5×), Bookmarks,
/// auto-resume, Star, Folders, and Share.
class AudioPlayerScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;
  final List<MediaLibraryItem>? playlist;

  const AudioPlayerScreen({
    super.key,
    required this.item,
    required this.initialMeta,
    this.playlist,
  });

  @override
  ConsumerState<AudioPlayerScreen> createState() => _AudioPlayerScreenState();
}

class _AudioPlayerScreenState extends ConsumerState<AudioPlayerScreen>
    with SingleTickerProviderStateMixin {
  static const List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5];

  late MediaLibraryItem _currentItem;
  late List<MediaLibraryItem> _queue;
  int _queueIndex = 0;

  final AudioPlayer _player = AudioPlayer();
  late final AnimationController _eqCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<void>? _completeSub;
  Timer? _saveTimer;
  Timer? _sleepTimer;
  int _sleepRemainingSec = 0;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration? _loopA;
  Duration? _loopB;
  final List<Duration> _bookmarks = [];

  bool _playing = false;
  bool _shuffle = false;
  _AudioRepeatMode _repeat = _AudioRepeatMode.off;
  bool _loading = true;
  bool _isStarred = false;
  double _speed = 1.0;
  String? _webBlobUrl;

  @override
  void initState() {
    super.initState();
    _currentItem = widget.item;
    final incoming = widget.playlist ?? const [];
    _queue = incoming.isNotEmpty
        ? List<MediaLibraryItem>.from(incoming)
        : [widget.item];
    _queueIndex = _queue.indexWhere((e) => e.stableKey == _currentItem.stableKey);
    if (_queueIndex < 0) _queueIndex = 0;
    _isStarred = widget.initialMeta.isStarred;
    unawaited(_initAudio());
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _sleepTimer?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _completeSub?.cancel();
    _eqCtrl.dispose();
    unawaited(
      MediaLibraryService.instance.saveLastAudioPosition(
        _currentItem.stableKey,
        _position.inMilliseconds,
      ),
    );
    unawaited(_player.dispose());
    if (_webBlobUrl != null) {
      MediaLibraryBridge.instance.revokeWebVideoObjectUrl(_webBlobUrl);
    }
    super.dispose();
  }

  Future<void> _initAudio() async {
    _posSub ??= _player.onPositionChanged.listen((p) {
      if (!mounted) return;
      if (_loopA != null && _loopB != null && _loopB! > _loopA! && p >= _loopB!) {
        unawaited(_player.seek(_loopA!));
      }
      setState(() => _position = p);
    });
    _durSub ??= _player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _duration = d);
    });
    _stateSub ??= _player.onPlayerStateChanged.listen((st) {
      final isPl = st == PlayerState.playing;
      if (isPl) {
        _eqCtrl.repeat(reverse: true);
      } else {
        _eqCtrl.stop();
      }
      if (mounted) setState(() => _playing = isPl);
    });
    _completeSub ??= _player.onPlayerComplete.listen((_) {
      if (_repeat == _AudioRepeatMode.one) {
        unawaited(_player.seek(Duration.zero));
        unawaited(_player.resume());
      } else if (_queue.length > 1) {
        unawaited(_nextTrack(auto: true));
      }
    });

    await _loadCurrentTrack(resumeMs: widget.initialMeta.lastAudioPositionMs);
    _saveTimer?.cancel();
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_playing) {
        unawaited(
          MediaLibraryService.instance.saveLastAudioPosition(
            _currentItem.stableKey,
            _position.inMilliseconds,
          ),
        );
      }
    });
  }

  Future<void> _loadCurrentTrack({int resumeMs = 0}) async {
    setState(() => _loading = true);
    try {
      await _player.stop();
      if (_webBlobUrl != null) {
        MediaLibraryBridge.instance.revokeWebVideoObjectUrl(_webBlobUrl);
        _webBlobUrl = null;
      }
      Source? src;
      if (kIsWeb &&
          _currentItem.webBytes != null &&
          _currentItem.webBytes!.isNotEmpty) {
        src = BytesSource(Uint8List.fromList(_currentItem.webBytes!));
      } else if (kIsWeb) {
        final bytes = await readMediaItemBytes(_currentItem);
        if (bytes != null) {
          _webBlobUrl = MediaLibraryBridge.instance
              .createWebVideoObjectUrl(bytes, _currentItem.mimeType);
          if (_webBlobUrl != null) src = UrlSource(_webBlobUrl!);
        }
      } else if (_currentItem.path.isNotEmpty) {
        src = DeviceFileSource(_currentItem.path);
      } else if (_currentItem.contentUri.isNotEmpty) {
        src = UrlSource(_currentItem.contentUri);
      }
      if (src != null) {
        await _player.setSource(src);
        await _player.setPlaybackRate(_speed);
        if (resumeMs > 1500) {
          await _player.seek(Duration(milliseconds: resumeMs));
        }
        await _player.resume();
      }
    } catch (_) {
      // Handled gracefully with Open External App action
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _playIndex(int idx) async {
    if (idx < 0 || idx >= _queue.length) return;
    final meta = await MediaLibraryService.instance.getMeta(_queue[idx].stableKey);
    if (!mounted) return;
    setState(() {
      _queueIndex = idx;
      _currentItem = _queue[idx];
      _isStarred = meta.isStarred;
      _position = Duration.zero;
      _loopA = null;
      _loopB = null;
      _bookmarks.clear();
    });
    await _loadCurrentTrack(resumeMs: meta.lastAudioPositionMs);
  }

  Future<void> _nextTrack({bool auto = false}) async {
    if (_queue.length <= 1) return;
    if (_shuffle) {
      final next = math.Random().nextInt(_queue.length);
      await _playIndex(next);
      return;
    }
    if (_queueIndex + 1 < _queue.length) {
      await _playIndex(_queueIndex + 1);
    } else if (_repeat == _AudioRepeatMode.all || !auto) {
      await _playIndex(0);
    }
  }

  Future<void> _prevTrack() async {
    if (_position.inSeconds > 4) {
      await _player.seek(Duration.zero);
      return;
    }
    if (_queueIndex > 0) {
      await _playIndex(_queueIndex - 1);
    } else if (_queue.length > 1) {
      await _playIndex(_queue.length - 1);
    }
  }

  void _startSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    if (minutes <= 0) {
      setState(() => _sleepRemainingSec = 0);
      return;
    }
    setState(() => _sleepRemainingSec = minutes * 60);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (tm) {
      if (!mounted) {
        tm.cancel();
        return;
      }
      if (_sleepRemainingSec <= 1) {
        tm.cancel();
        unawaited(_player.pause());
        setState(() => _sleepRemainingSec = 0);
      } else {
        setState(() => _sleepRemainingSec--);
      }
    });
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  void _openQueueSheet() {
    final t = ref.read(stringsProvider);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                '${t.proQueue} (${_queue.length})',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _queue.length,
                itemBuilder: (_, i) {
                  final it = _queue[i];
                  final active = i == _queueIndex;
                  return ListTile(
                    leading: Icon(
                      active
                          ? Icons.graphic_eq_rounded
                          : Icons.audiotrack_rounded,
                      color: active ? const Color(0xFF7C3AED) : null,
                    ),
                    title: Text(
                      it.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      unawaited(_playIndex(i));
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final accent = MediaFormatMeta.accent(MediaKind.audio);
    final headerBg = AppBranding.headerColor(isDark: isDark);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: headerBg,
        foregroundColor: Colors.white,
        title: Text(
          _currentItem.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: t.mediaTabStarred,
            icon: Icon(
              _isStarred ? Icons.star_rounded : Icons.star_outline_rounded,
              color: _isStarred ? const Color(0xFFFACC15) : Colors.white,
            ),
            onPressed: () async {
              final updated = await confirmUnstarAndToggle(
                context,
                strings: t,
                itemKey: _currentItem.stableKey,
                currentlyStarred: _isStarred,
              );
              if (updated != null && mounted) {
                setState(() => _isStarred = updated.isStarred);
              }
            },
          ),
          if (_queue.length > 1)
            IconButton(
              tooltip: t.proQueue,
              icon: const Icon(Icons.queue_music_rounded),
              onPressed: _openQueueSheet,
            ),
          PopupMenuButton<String>(
            onSelected: (act) async {
              if (act == 'folder') {
                final m =
                    await MediaLibraryService.instance.getMeta(_currentItem.stableKey);
                if (!context.mounted) return;
                await showAssignMediaFoldersDialog(
                  context,
                  strings: t,
                  itemKey: _currentItem.stableKey,
                  initialFolderIds: m.folderIds,
                );
              } else if (act == 'share') {
                await shareMediaItem(_currentItem);
              } else if (act == 'external') {
                final ok = await MediaLibraryBridge.instance.openExternalApp(
                  filePath: _currentItem.path,
                  contentUri: _currentItem.contentUri,
                  mimeType: _currentItem.mimeType,
                );
                if (!ok && context.mounted) {
                  showTopForegroundNotice(
                    context,
                    message: t.mediaOpenError,
                    textDirection: t.textDirection,
                  );
                }
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'folder', child: Text(t.anyFileAddToFolders)),
              PopupMenuItem(value: 'share', child: Text(t.share)),
              if (!kIsWeb)
                PopupMenuItem(
                  value: 'external',
                  child: Text(t.anyFileOpenExternal),
                ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          child: Column(
            children: [
              const Spacer(),
              // Animated Poweramp-style EQ visualizer card
              Container(
                width: 196,
                height: 196,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      accent.withValues(alpha: isDark ? 0.36 : 0.2),
                      const Color(0xFF047857)
                          .withValues(alpha: isDark ? 0.28 : 0.12),
                    ],
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: accent.withValues(alpha: 0.4), width: 2),
                ),
                child: AnimatedBuilder(
                  animation: _eqCtrl,
                  builder: (_, __) {
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (int i = 0; i < 9; i++)
                          Container(
                            width: 8,
                            height: _playing
                                ? (24 +
                                    66 *
                                        (0.35 +
                                            0.65 *
                                                math
                                                    .sin(_eqCtrl.value *
                                                            math.pi +
                                                        i * 0.7)
                                                    .abs()))
                                : 18,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: i.isEven ? accent : const Color(0xFF10B981),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 18),
              Text(
                _currentItem.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  _currentItem.effectiveExtension.toUpperCase(),
                  _currentItem.formattedSize,
                  if (_sleepRemainingSec > 0)
                    '💤 ${(_sleepRemainingSec / 60).ceil()}${t.proMinutes}',
                ].join(' • '),
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              const Spacer(),

              // Seekbar
              Slider(
                value: _duration.inMilliseconds > 0
                    ? _position.inMilliseconds
                        .clamp(0, _duration.inMilliseconds)
                        .toDouble()
                    : 0.0,
                min: 0.0,
                max: _duration.inMilliseconds > 0
                    ? _duration.inMilliseconds.toDouble()
                    : 1.0,
                activeColor: accent,
                onChanged: (v) {
                  unawaited(_player.seek(Duration(milliseconds: v.round())));
                },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_fmt(_position), style: const TextStyle(fontSize: 12)),
                  Text(_fmt(_duration), style: const TextStyle(fontSize: 12)),
                ],
              ),
              const SizedBox(height: 14),

              // Main Transport Controls
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    iconSize: 28,
                    icon: const Icon(Icons.skip_previous_rounded),
                    onPressed: () => unawaited(_prevTrack()),
                  ),
                  IconButton(
                    iconSize: 30,
                    icon: const Icon(Icons.replay_10_rounded),
                    onPressed: () => unawaited(
                      _player.seek(
                        _position - const Duration(seconds: 10) < Duration.zero
                            ? Duration.zero
                            : _position - const Duration(seconds: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      shape: const CircleBorder(),
                      minimumSize: const Size(68, 68),
                    ),
                    onPressed: _loading
                        ? null
                        : () {
                            if (_playing) {
                              unawaited(_player.pause());
                            } else {
                              unawaited(_player.resume());
                            }
                          },
                    child: _loading
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            _playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 36,
                          ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    iconSize: 30,
                    icon: const Icon(Icons.forward_10_rounded),
                    onPressed: () => unawaited(
                      _player.seek(_position + const Duration(seconds: 10)),
                    ),
                  ),
                  IconButton(
                    iconSize: 28,
                    icon: const Icon(Icons.skip_next_rounded),
                    onPressed: _queue.length > 1
                        ? () => unawaited(_nextTrack())
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Pro utility bar: Speed, Shuffle, Repeat, A-B Loop, Sleep Timer, Bookmark
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  PopupMenuButton<double>(
                    onSelected: (sp) {
                      setState(() => _speed = sp);
                      unawaited(_player.setPlaybackRate(sp));
                    },
                    itemBuilder: (_) => [
                      for (final sp in _speeds)
                        PopupMenuItem(value: sp, child: Text('$sp×')),
                    ],
                    child: Chip(
                      avatar: const Icon(Icons.speed_rounded, size: 16),
                      label: Text('$_speed×'),
                    ),
                  ),
                  FilterChip(
                    selected: _shuffle,
                    avatar: const Icon(Icons.shuffle_rounded, size: 16),
                    label: Text(t.proShuffle),
                    onSelected: (v) => setState(() => _shuffle = v),
                  ),
                  ActionChip(
                    avatar: Icon(
                      _repeat == _AudioRepeatMode.one
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                      size: 16,
                      color: _repeat != _AudioRepeatMode.off ? accent : null,
                    ),
                    label: Text(
                      _repeat == _AudioRepeatMode.off
                          ? t.proRepeat
                          : (_repeat == _AudioRepeatMode.one ? '1' : 'All'),
                    ),
                    onPressed: () {
                      setState(() {
                        _repeat = _AudioRepeatMode.values[
                            (_repeat.index + 1) % _AudioRepeatMode.values.length];
                      });
                    },
                  ),
                  ActionChip(
                    avatar: Icon(
                      Icons.repeat_rounded,
                      size: 16,
                      color: _loopA != null ? accent : null,
                    ),
                    label: Text(
                      _loopA == null
                          ? t.proABLoop
                          : (_loopB == null ? 'A*' : 'A–B'),
                    ),
                    onPressed: () {
                      setState(() {
                        if (_loopA == null) {
                          _loopA = _position;
                        } else if (_loopB == null) {
                          _loopB = _position > _loopA! ? _position : null;
                        } else {
                          _loopA = null;
                          _loopB = null;
                        }
                      });
                    },
                  ),
                  PopupMenuButton<int>(
                    onSelected: _startSleepTimer,
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 0, child: Text(t.proNoTimer)),
                      for (final m in [10, 15, 30, 60])
                        PopupMenuItem(value: m, child: Text('$m ${t.proMinutes}')),
                    ],
                    child: Chip(
                      avatar: const Icon(Icons.bedtime_outlined, size: 16),
                      label: Text(
                        _sleepRemainingSec > 0
                            ? '${(_sleepRemainingSec / 60).ceil()}m'
                            : t.proSleepTimer,
                      ),
                    ),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.bookmark_add_outlined, size: 16),
                    label: Text(
                      _bookmarks.isEmpty
                          ? t.proBookmark
                          : '${_bookmarks.length}',
                    ),
                    onPressed: () {
                      setState(() => _bookmarks.add(_position));
                      showTopForegroundNotice(
                        context,
                        message: '${t.proBookmark}: ${_fmt(_position)}',
                        textDirection: t.textDirection,
                      );
                    },
                  ),
                ],
              ),
              if (_bookmarks.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final bm in _bookmarks)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            label: Text(_fmt(bm),
                                style: const TextStyle(fontSize: 11.5)),
                            onPressed: () => unawaited(_player.seek(bm)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}
