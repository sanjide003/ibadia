import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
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
import '../widgets/tv_mode_widgets.dart';
import 'pdf_reader_screen.dart';
import 'video_player_screen.dart';

enum _MediaTab { all, pdfs, videos, starred, folders }

enum _MediaSort { recent, name, size, type }

/// Home Feature Screen: PDF & Video Library with Android All Files Access
/// auto-scan, manual Import (Android & Web), Star, Virtual Folders, Rename,
/// Sort, Search, and seamless navigation to PdfReaderScreen / VideoPlayerScreen.
class MediaLibraryScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem? initialExternalItem;

  const MediaLibraryScreen({super.key, this.initialExternalItem});

  @override
  ConsumerState<MediaLibraryScreen> createState() => _MediaLibraryScreenState();
}

class _MediaLibraryScreenState extends ConsumerState<MediaLibraryScreen>
    with WidgetsBindingObserver {
  final TextEditingController _searchCtrl = TextEditingController();
  final Map<String, Uint8List?> _thumbCache = {};

  _MediaTab _tab = _MediaTab.all;
  _MediaSort _sort = _MediaSort.recent;
  String? _openedFolderId;

  bool _loading = true;
  bool _scanning = false;
  StoragePermissionInfo _permInfo = StoragePermissionInfo.unsupported;
  List<MediaLibraryItem> _deviceItems = const [];
  List<MediaFolder> _folders = const [];
  Map<String, MediaItemMeta> _metaMap = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initialLoad());
    final ext = widget.initialExternalItem;
    if (ext != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openItem(ext);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        MediaLibraryBridge.instance.isNativeAutoScanSupported) {
      unawaited(_refreshStorageAndScan(silent: true));
    }
  }

  Future<void> _initialLoad() async {
    final folders = await MediaLibraryService.instance.loadFolders();
    final meta = await MediaLibraryService.instance.loadAllMeta();
    final perm = await MediaLibraryBridge.instance.getStoragePermissionStatus();
    if (!mounted) return;
    setState(() {
      _folders = folders;
      _metaMap = meta;
      _permInfo = perm;
      _loading = false;
    });
    if (MediaLibraryBridge.instance.isNativeAutoScanSupported) {
      await _refreshStorageAndScan(silent: false);
    }
  }

  Future<void> _refreshStorageAndScan({required bool silent}) async {
    if (!silent && mounted) setState(() => _scanning = true);
    final perm = await MediaLibraryBridge.instance.getStoragePermissionStatus();
    final scanned = await MediaLibraryBridge.instance.scanAllDeviceMedia();
    final meta = await MediaLibraryService.instance.loadAllMeta();
    if (!mounted) return;
    setState(() {
      _permInfo = perm;
      _deviceItems = scanned;
      _metaMap = meta;
      _scanning = false;
    });
  }

  Future<void> _importFiles(AppStrings t) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const [
          'pdf',
          'mp4',
          'mkv',
          'webm',
          'mov',
          'avi',
          '3gp',
          'm4v',
        ],
        allowMultiple: true,
        withData: kIsWeb,
      );
      if (result == null || result.files.isEmpty) return;
      MediaLibraryItem? firstImported;
      for (final pf in result.files) {
        final lower = pf.name.toLowerCase();
        final isPdf = lower.endsWith('.pdf') ||
            (pf.extension?.toLowerCase() == 'pdf');
        final item = MediaLibraryItem(
          id: 'imp_${DateTime.now().millisecondsSinceEpoch}_${pf.name.hashCode}',
          name: pf.name,
          path: kIsWeb ? '' : (pf.path ?? ''),
          contentUri: '',
          mimeType: isPdf
              ? 'application/pdf'
              : 'video/${pf.extension?.toLowerCase() ?? 'mp4'}',
          sizeBytes: pf.size,
          dateModifiedMs: DateTime.now().millisecondsSinceEpoch,
          durationMs: 0,
          kind: isPdf ? MediaKind.pdf : MediaKind.video,
          webBytes: kIsWeb ? pf.bytes : null,
        );
        MediaLibraryService.instance.rememberImportedItem(item);
        firstImported ??= item;
      }
      if (!mounted) return;
      setState(() {});
      if (result.files.length == 1 && firstImported != null) {
        _openItem(firstImported);
      }
    } catch (_) {
      if (!mounted) return;
      showTopForegroundNotice(
        context,
        message: t.mediaOpenError,
        textDirection: t.textDirection,
        icon: Icons.error_outline_rounded,
      );
    }
  }

  List<MediaLibraryItem> get _allCombinedItems {
    final map = <String, MediaLibraryItem>{};
    for (final imp in MediaLibraryService.instance.importedItems) {
      map[imp.stableKey] = imp;
    }
    for (final dev in _deviceItems) {
      map.putIfAbsent(dev.stableKey, () => dev);
    }
    return map.values.toList();
  }

  String _displayTitleOf(MediaLibraryItem item) {
    final custom = _metaMap[item.stableKey]?.customTitle;
    return (custom != null && custom.trim().isNotEmpty)
        ? custom.trim()
        : item.name;
  }

  List<MediaLibraryItem> _filteredAndSortedItems() {
    final q = _searchCtrl.text.trim().toLowerCase();
    var list = _allCombinedItems.where((item) {
      final meta = _metaMap[item.stableKey];
      if (_openedFolderId != null) {
        if (meta == null || !meta.folderIds.contains(_openedFolderId)) {
          return false;
        }
      } else {
        switch (_tab) {
          case _MediaTab.pdfs:
            if (!item.isPdf) return false;
          case _MediaTab.videos:
            if (!item.isVideo) return false;
          case _MediaTab.starred:
            if (!(meta?.isStarred ?? false)) return false;
          case _MediaTab.all:
          case _MediaTab.folders:
            break;
        }
      }
      if (q.isNotEmpty) {
        final title = _displayTitleOf(item).toLowerCase();
        final raw = item.name.toLowerCase();
        if (!title.contains(q) && !raw.contains(q)) return false;
      }
      return true;
    }).toList();

    switch (_sort) {
      case _MediaSort.recent:
        list.sort((a, b) => b.dateModifiedMs.compareTo(a.dateModifiedMs));
      case _MediaSort.name:
        list.sort(
          (a, b) => _displayTitleOf(a)
              .toLowerCase()
              .compareTo(_displayTitleOf(b).toLowerCase()),
        );
      case _MediaSort.size:
        list.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
      case _MediaSort.type:
        list.sort((a, b) => a.kind.index.compareTo(b.kind.index));
    }
    return list;
  }

  Future<void> _openItem(MediaLibraryItem item) async {
    if (item.isPdf) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => PdfReaderScreen(item: item)),
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => VideoPlayerScreen(item: item)),
      );
    }
    final refreshedMeta = await MediaLibraryService.instance.loadAllMeta();
    if (!mounted) return;
    setState(() => _metaMap = refreshedMeta);
  }

  Future<void> _createFolder(AppStrings t) async {
    final name = await showMediaRenameDialog(
      context,
      strings: t,
      title: t.mediaCreateFolder,
      currentName: '',
    );
    if (name == null) return;
    final updated = await MediaLibraryService.instance.createFolder(name);
    if (!mounted) return;
    setState(() => _folders = updated);
  }

  Future<void> _renameFolder(MediaFolder folder, AppStrings t) async {
    final name = await showMediaRenameDialog(
      context,
      strings: t,
      title: t.mediaRenameFolder,
      currentName: folder.name,
    );
    if (name == null) return;
    final updated =
        await MediaLibraryService.instance.renameFolder(folder.id, name);
    if (!mounted) return;
    setState(() => _folders = updated);
  }

  Future<void> _deleteFolder(MediaFolder folder, AppStrings t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.mediaDeleteFolder),
          content: Text(t.mediaDeleteFolderNote),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t.closeLabel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB91C1C),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.whiteboardDeleteLabel),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final updated = await MediaLibraryService.instance.deleteFolder(folder.id);
    final meta = await MediaLibraryService.instance.loadAllMeta();
    if (!mounted) return;
    setState(() {
      _folders = updated;
      _metaMap = meta;
      if (_openedFolderId == folder.id) _openedFolderId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final canvasBg = isDark ? const Color(0xFF0A0D0C) : const Color(0xFFF6F9F7);
    final openedFolder = _openedFolderId == null
        ? null
        : _folders.where((f) => f.id == _openedFolderId).firstOrNull;

    return Directionality(
      textDirection: t.textDirection,
      child: Scaffold(
        backgroundColor: canvasBg,
        appBar: AppBar(
          backgroundColor: headerBg,
          foregroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () {
              if (_openedFolderId != null) {
                setState(() => _openedFolderId = null);
              } else {
                Navigator.of(context).pop();
              }
            },
          ),
          title: Text(
            openedFolder != null ? openedFolder.name : t.mediaLibraryTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          actions: [
            IconButton(
              tooltip: t.mediaImportFiles,
              icon: const Icon(Icons.add_rounded),
              onPressed: () => unawaited(_importFiles(t)),
            ),
            if (MediaLibraryBridge.instance.isNativeAutoScanSupported)
              IconButton(
                tooltip: t.mediaRescan,
                icon: _scanning
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded),
                onPressed: _scanning
                    ? null
                    : () => unawaited(_refreshStorageAndScan(silent: false)),
              ),
            PopupMenuButton<_MediaSort>(
              tooltip: 'Sort',
              icon: const Icon(Icons.sort_rounded),
              onSelected: (s) => setState(() => _sort = s),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _MediaSort.recent,
                  child: Text(t.mediaSortRecent),
                ),
                PopupMenuItem(
                  value: _MediaSort.name,
                  child: Text(t.mediaSortName),
                ),
                PopupMenuItem(
                  value: _MediaSort.size,
                  child: Text(t.mediaSortSize),
                ),
                PopupMenuItem(
                  value: _MediaSort.type,
                  child: Text(t.mediaSortType),
                ),
              ],
            ),
          ],
        ),
        floatingActionButton: (_tab == _MediaTab.folders && _openedFolderId == null)
            ? FloatingActionButton.extended(
                backgroundColor: headerBg,
                foregroundColor: Colors.white,
                onPressed: () => unawaited(_createFolder(t)),
                icon: const Icon(Icons.create_new_folder_rounded),
                label: Text(t.mediaCreateFolder),
              )
            : null,
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  // Search field
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: t.mediaSearchHint,
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: _searchCtrl.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() {});
                                },
                              ),
                        isDense: true,
                        filled: true,
                        fillColor:
                            isDark ? const Color(0xFF141A17) : Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: Colors.grey.withValues(alpha: 0.28),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Filter tabs (hidden when drilling inside a folder)
                  if (_openedFolderId == null)
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        children: [
                          _TabButton(
                            label: t.mediaTabAll,
                            selected: _tab == _MediaTab.all,
                            accent: headerBg,
                            onTap: () => setState(() => _tab = _MediaTab.all),
                          ),
                          _TabButton(
                            label: t.mediaTabPdfs,
                            selected: _tab == _MediaTab.pdfs,
                            accent: const Color(0xFFDC2626),
                            onTap: () => setState(() => _tab = _MediaTab.pdfs),
                          ),
                          _TabButton(
                            label: t.mediaTabVideos,
                            selected: _tab == _MediaTab.videos,
                            accent: const Color(0xFF2563EB),
                            onTap: () =>
                                setState(() => _tab = _MediaTab.videos),
                          ),
                          _TabButton(
                            label: t.mediaTabStarred,
                            selected: _tab == _MediaTab.starred,
                            accent: const Color(0xFFD97706),
                            onTap: () =>
                                setState(() => _tab = _MediaTab.starred),
                          ),
                          _TabButton(
                            label: t.mediaTabFolders,
                            selected: _tab == _MediaTab.folders,
                            accent: const Color(0xFF047857),
                            onTap: () =>
                                setState(() => _tab = _MediaTab.folders),
                          ),
                        ],
                      ),
                    ),

                  // Android All Files Access prompt or Web Import hint
                  if (MediaLibraryBridge.instance.isNativeAutoScanSupported &&
                      !_permInfo.granted &&
                      _openedFolderId == null)
                    _buildPermissionBanner(t, headerBg, isDark)
                  else if (kIsWeb && _allCombinedItems.isEmpty)
                    _buildWebHintBanner(t, headerBg, isDark),

                  const SizedBox(height: 6),

                  // Main content
                  Expanded(
                    child: (_tab == _MediaTab.folders && _openedFolderId == null)
                        ? _buildFoldersList(t, isDark, headerBg)
                        : _buildItemsList(t, isDark, headerBg),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildPermissionBanner(AppStrings t, Color headerBg, bool isDark) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 2),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: headerBg.withValues(alpha: isDark ? 0.22 : 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: headerBg.withValues(alpha: 0.32)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.folder_special_rounded, color: headerBg, size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.mediaPermissionTitle,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  t.mediaPermissionDesc,
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: headerBg,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 34),
                      ),
                      onPressed: () async {
                        await MediaLibraryBridge.instance
                            .requestAllFilesAccess();
                      },
                      child: Text(t.mediaGrantAccess),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                      ),
                      onPressed: () => unawaited(_importFiles(t)),
                      child: Text(t.mediaImportFiles),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWebHintBanner(AppStrings t, Color headerBg, bool isDark) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 2),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: headerBg.withValues(alpha: isDark ? 0.2 : 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: headerBg.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          Icon(Icons.upload_file_rounded, color: headerBg, size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              t.mediaWebHint,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: headerBg,
              foregroundColor: Colors.white,
            ),
            onPressed: () => unawaited(_importFiles(t)),
            child: Text(t.mediaImportFiles),
          ),
        ],
      ),
    );
  }

  Widget _buildFoldersList(AppStrings t, bool isDark, Color headerBg) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final visible = _folders
        .where((f) => q.isEmpty || f.name.toLowerCase().contains(q))
        .toList();
    if (visible.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            t.mediaNoFolders,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
      itemCount: visible.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final folder = visible[i];
        final count = _allCombinedItems.where((it) {
          final m = _metaMap[it.stableKey];
          return m != null && m.folderIds.contains(folder.id);
        }).length;
        return Material(
          color: isDark ? const Color(0xFF141A17) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          child: ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: Colors.grey.withValues(alpha: 0.2)),
            ),
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: headerBg.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.folder_rounded, color: headerBg),
            ),
            title: Text(
              folder.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('$count ${t.mediaAllItemsCount}'),
            onTap: () => setState(() => _openedFolderId = folder.id),
            trailing: PopupMenuButton<String>(
              onSelected: (act) {
                if (act == 'rename') unawaited(_renameFolder(folder, t));
                if (act == 'delete') unawaited(_deleteFolder(folder, t));
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'rename',
                  child: Text(t.mediaRenameFolder),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    t.mediaDeleteFolder,
                    style: const TextStyle(color: Color(0xFFB91C1C)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildItemsList(AppStrings t, bool isDark, Color headerBg) {
    final items = _filteredAndSortedItems();
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.library_books_outlined,
                size: 46,
                color: Theme.of(context)
                    .colorScheme
                    .onSurfaceVariant
                    .withValues(alpha: 0.45),
              ),
              const SizedBox(height: 10),
              Text(
                _scanning ? t.mediaScanning : t.mediaEmptyLibrary,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final item = items[i];
        final meta = _metaMap[item.stableKey] ?? const MediaItemMeta();
        final title = _displayTitleOf(item);
        return _MediaItemTile(
          item: item,
          displayTitle: title,
          meta: meta,
          isDark: isDark,
          thumbBytes: _thumbCache[item.stableKey],
          onNeedThumb: () {
            if (_thumbCache.containsKey(item.stableKey) ||
                !item.isVideo ||
                !MediaLibraryBridge.instance.isNativeAutoScanSupported) {
              return;
            }
            _thumbCache[item.stableKey] = null;
            unawaited(
              MediaLibraryBridge.instance.getVideoThumbnail(item).then((bytes) {
                if (mounted && bytes != null) {
                  setState(() => _thumbCache[item.stableKey] = bytes);
                }
              }),
            );
          },
          strings: t,
          onTap: () => unawaited(_openItem(item)),
          onToggleStar: () async {
            final next =
                await MediaLibraryService.instance.toggleStar(item.stableKey);
            if (!mounted) return;
            setState(() => _metaMap = {..._metaMap, item.stableKey: next});
          },
          onRename: () async {
            final nextName = await showMediaRenameDialog(
              context,
              strings: t,
              title: t.mediaRenameFile,
              currentName: title,
            );
            if (nextName == null) return;
            final next = await MediaLibraryService.instance
                .setCustomTitle(item.stableKey, nextName);
            if (!mounted) return;
            setState(() => _metaMap = {..._metaMap, item.stableKey: next});
          },
          onFolders: () async {
            final updated = await showAssignMediaFoldersDialog(
              context,
              strings: t,
              itemKey: item.stableKey,
              initialFolderIds: meta.folderIds,
            );
            if (updated == null || !mounted) return;
            setState(() {
              _metaMap = {
                ..._metaMap,
                item.stableKey: meta.copyWith(folderIds: updated),
              };
            });
          },
          onShare: () => unawaited(shareMediaItem(item, displayTitle: title)),
          onDetails: () => _showDetailsDialog(item, title, t),
        );
      },
    );
  }

  void _showDetailsDialog(MediaLibraryItem item, String title, AppStrings t) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.mediaFileDetails),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('Type: ${item.isPdf ? 'PDF' : 'Video'} (${item.mimeType})'),
              Text('Size: ${item.formattedSize}'),
              if (item.formattedDuration.isNotEmpty)
                Text('Duration: ${item.formattedDuration}'),
              if (item.path.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    item.path,
                    style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t.closeLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _TabButton({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8, top: 2, bottom: 2),
      child: Material(
        color: selected ? accent : accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : accent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaItemTile extends StatelessWidget {
  final MediaLibraryItem item;
  final String displayTitle;
  final MediaItemMeta meta;
  final bool isDark;
  final Uint8List? thumbBytes;
  final VoidCallback onNeedThumb;
  final AppStrings strings;
  final VoidCallback onTap;
  final VoidCallback onToggleStar;
  final VoidCallback onRename;
  final VoidCallback onFolders;
  final VoidCallback onShare;
  final VoidCallback onDetails;

  const _MediaItemTile({
    required this.item,
    required this.displayTitle,
    required this.meta,
    required this.isDark,
    required this.thumbBytes,
    required this.onNeedThumb,
    required this.strings,
    required this.onTap,
    required this.onToggleStar,
    required this.onRename,
    required this.onFolders,
    required this.onShare,
    required this.onDetails,
  });

  @override
  Widget build(BuildContext context) {
    if (item.isVideo && thumbBytes == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onNeedThumb());
    }
    final Color accent =
        item.isPdf ? const Color(0xFFDC2626) : const Color(0xFF2563EB);
    final subtitleParts = <String>[
      item.isPdf ? 'PDF' : 'VIDEO',
      item.formattedSize,
      if (item.formattedDuration.isNotEmpty) item.formattedDuration,
      if (item.isPdf && meta.lastPdfPage > 0)
        '${strings.mediaPageLabel} ${meta.lastPdfPage + 1}',
    ];

    return Material(
      color: isDark ? const Color(0xFF141A17) : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
          ),
          child: Row(
            children: [
              // Thumbnail / type icon
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: thumbBytes != null
                      ? Image.memory(thumbBytes!, fit: BoxFit.cover)
                      : Container(
                          color: accent.withValues(alpha: 0.12),
                          child: Icon(
                            item.isPdf
                                ? Icons.picture_as_pdf_rounded
                                : Icons.play_circle_fill_rounded,
                            color: accent,
                            size: 26,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitleParts.join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  meta.isStarred
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  color: meta.isStarred
                      ? const Color(0xFFF59E0B)
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                onPressed: onToggleStar,
              ),
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                onSelected: (act) {
                  switch (act) {
                    case 'rename':
                      onRename();
                    case 'folder':
                      onFolders();
                    case 'share':
                      onShare();
                    case 'details':
                      onDetails();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'rename',
                    child: Text(strings.mediaRenameFile),
                  ),
                  PopupMenuItem(
                    value: 'folder',
                    child: Text(strings.mediaAddToFolder),
                  ),
                  PopupMenuItem(
                    value: 'share',
                    child: Text(strings.share),
                  ),
                  PopupMenuItem(
                    value: 'details',
                    child: Text(strings.mediaFileDetails),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
