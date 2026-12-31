import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/config/app_flavor.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../services/ooxml_templates.dart';
import '../services/studio_pdf_export.dart';
import '../services/suite_links_bridge.dart';
import '../services/whiteboard_storage_service.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/standalone_apps_sheet.dart';
import '../widgets/web_pwa_widgets.dart';
import 'audio_player_screen.dart';
import 'document_scanner_screen.dart';
import 'image_editor_screen.dart';
import 'office_editor_screens.dart';
import 'pdf_reader_screen.dart';
import 'settings_screen.dart';
import 'video_player_screen.dart';
import 'whiteboard_screen.dart';

/// Shared dispatcher opening any [MediaLibraryItem] in its dedicated viewer/editor.
Future<void> openAnyMediaItem(
  BuildContext context,
  MediaLibraryItem item, {
  MediaItemMeta? meta,
  List<MediaLibraryItem>? queue,
  Uint8List? initialThumbnail,
  Map<String, Uint8List?>? thumbsMap,
}) async {
  final effectiveMeta =
      meta ?? await MediaLibraryService.instance.getMeta(item.stableKey);
  if (!context.mounted) return;
  Widget screen;
  final bool canEdit = AppFlavorConfig.currentSpec.canEditAnyFile;
  switch (item.kind) {
    case MediaKind.pdf:
      screen = PdfReaderScreen(item: item);
      break;
    case MediaKind.video:
      screen = VideoPlayerScreen(
        item: item,
        playlist: queue?.where((e) => e.isVideo).toList(),
        initialThumbnail: initialThumbnail,
      );
      break;
    case MediaKind.audio:
      screen = AudioPlayerScreen(
        item: item,
        initialMeta: effectiveMeta,
        playlist: queue?.where((e) => e.isAudio).toList(),
      );
      break;
    case MediaKind.image:
      screen = canEdit
          ? ImageEditorScreen(
              item: item,
              initialMeta: effectiveMeta,
              queue: queue?.where((e) => e.isImage).toList(),
              initialThumbnail: initialThumbnail,
              thumbsMap: thumbsMap,
            )
          : _LightImagePreviewScreen(
              item: item,
              initialThumbnail: initialThumbnail,
            );
      break;
    case MediaKind.excel:
      screen = ExcelEditorScreen(
        item: item,
        initialMeta: effectiveMeta,
        readOnly: !canEdit,
      );
      break;
    case MediaKind.word:
      screen = WordTextEditorScreen(
        item: item,
        initialMeta: effectiveMeta,
        readOnly: !canEdit,
      );
      break;
    case MediaKind.ppt:
      screen = PptViewerEditorScreen(
        item: item,
        initialMeta: effectiveMeta,
        readOnly: !canEdit,
      );
      break;
    case MediaKind.whiteboard:
      if (!kIsWeb &&
          AppFlavorConfig.active == AppFlavor.anyfile &&
          (item.whiteboardNoteId ?? '').isNotEmpty) {
        final wbSpec = AppFlavorConfig.specFor(AppFlavor.whiteboard);
        final fullSpec = AppFlavorConfig.specFor(AppFlavor.full);
        final hasWb =
            await SuiteLinksBridge.instance.isAppInstalled(wbSpec.androidPackageId);
        final hasFull = !hasWb &&
            await SuiteLinksBridge.instance.isAppInstalled(fullSpec.androidPackageId);
        if (hasWb || hasFull) {
          await SuiteLinksBridge.instance.launchModule(
            AppFlavor.whiteboard,
            noteId: item.whiteboardNoteId,
          );
          return;
        }
      }
      screen = WhiteboardScreen(initialNoteId: item.whiteboardNoteId);
      break;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => screen),
  );
}

enum _HubView { home, starred, folders, downloads, kind, trash }

enum _SortMode { recent, name, size, type }

/// AnyFile — Unified Multi-Format Classroom Hub (PDF, Video, Audio, Image, Excel, Word, PPT, Whiteboard)
/// with instant cached boot, live delta sync, disk thumbnails, Starred, nested My Folders,
/// Ibadia Downloads, Trash (Restore / Delete Permanently), and full file actions.
class MediaLibraryScreen extends ConsumerStatefulWidget {
  const MediaLibraryScreen({super.key});

  @override
  ConsumerState<MediaLibraryScreen> createState() => _MediaLibraryScreenState();
}

class _MediaLibraryScreenState extends ConsumerState<MediaLibraryScreen>
    with WidgetsBindingObserver {
  final TextEditingController _searchCtrl = TextEditingController();
  final Map<String, Uint8List?> _thumbs = {};
  final Set<String> _thumbInFlight = {};

  List<MediaLibraryItem> _allItems = [];
  List<SavedWhiteboardNote> _wbNotes = [];
  List<MediaFolder> _folders = [];
  List<TrashMediaItem> _trashItems = [];
  Map<String, MediaItemMeta> _metaMap = {};
  StoragePermissionInfo _perm = StoragePermissionInfo.unsupported;

  bool _scanning = false;
  bool _initialLoaded = false;
  bool _waitingForPerm = false;
  String _searchQuery = '';
  _SortMode _sortMode = _SortMode.recent;

  _HubView _view = _HubView.home;
  MediaKind? _activeKind;
  String? _activeFolderChip;
  String? _activeFolderId; // null => top-level My Folders

  // Multi-select state across all non-Trash file lists
  bool _selectMode = false;
  final Set<String> _selectedKeys = {};

  // Universal Grid/List view & pinch-zoom density across all 8 categories.
  // Defaults: Grid for Videos & Images, List for all others (persisted in Hive).
  final Map<MediaKind, bool> _gridModeByKind = {
    MediaKind.video: true,
    MediaKind.image: true,
    MediaKind.pdf: false,
    MediaKind.excel: false,
    MediaKind.word: false,
    MediaKind.ppt: false,
    MediaKind.whiteboard: false,
    MediaKind.audio: false,
  };
  final Map<MediaKind, int> _gridColsByKind = {};
  final Map<int, Offset> _gridPointerPositions = {};
  final ScrollController _gridScrollCtrl = ScrollController();
  final GlobalKey _gridViewportKey = GlobalKey();
  double _gridPinchStartDist = 0.0;
  int _gridPinchStartCols = 3;
  bool _gridPinching = false;
  bool _showGridColsBadge = false;
  Timer? _gridBadgeTimer;

  // Sweep (drag-to-toggle-select) state across all 8 category grids
  bool _sweepCandidate = false;
  bool _sweepLockedScroll = false;
  Offset _sweepStartGlobal = Offset.zero;
  final Set<String> _sweepVisitedKeys = {};

  bool _isGridCapableKind(MediaKind? kind) => kind != null;

  bool _isSweepCapableKind(MediaKind? kind) => kind != null;

  bool _isGridActiveForCurrent() =>
      _view == _HubView.kind &&
      _isGridCapableKind(_activeKind) &&
      (_gridModeByKind[_activeKind!] ??
          (_activeKind == MediaKind.video || _activeKind == MediaKind.image));

  int _defaultColsForWidth(double width) =>
      width >= 900 ? 5 : (width >= 600 ? 4 : 3);

  int _gridColsFor(MediaKind kind, double width) =>
      (_gridColsByKind[kind] ?? _defaultColsForWidth(width)).clamp(1, 8);

  void _flashGridColsBadge() {
    _gridBadgeTimer?.cancel();
    if (!_showGridColsBadge && mounted) {
      setState(() => _showGridColsBadge = true);
    }
    _gridBadgeTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _showGridColsBadge = false);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MediaLibraryBridge.instance.setOnMediaChangedHandler(() {
      if (mounted) unawaited(_scanIncremental());
    });
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _gridBadgeTimer?.cancel();
    _gridScrollCtrl.dispose();
    WidgetsBinding.instance.removeObserver(this);
    MediaLibraryBridge.instance.setOnMediaChangedHandler(null);
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_reloadMetaAndFolders());
      if (_waitingForPerm) {
        _waitingForPerm = false;
        unawaited(_refreshPermissionAndScan());
      } else if (MediaLibraryBridge.instance.isNativeAutoScanSupported) {
        unawaited(_scanIncremental());
      }
    }
  }

  MediaLibraryItem _wbNoteToItem(SavedWhiteboardNote note) {
    final approxBytes = note.lines.length * 120 +
        note.strokes.length * 80 +
        note.images.length * 25000;
    return MediaLibraryItem(
      id: 'wb:${note.id}',
      name: note.title,
      path: '',
      contentUri: '',
      mimeType: 'application/pdf',
      extension: 'wb',
      sizeBytes: approxBytes,
      dateModifiedMs: note.updatedAtMs,
      durationMs: 0,
      kind: MediaKind.whiteboard,
      whiteboardNoteId: note.id,
    );
  }

  List<MediaLibraryItem> _mergeAll({
    List<MediaLibraryItem> scanned = const [],
    List<SavedWhiteboardNote>? wbNotes,
  }) {
    final byKey = <String, MediaLibraryItem>{};
    for (final item in MediaLibraryService.instance.importedItems) {
      byKey[item.stableKey] = item;
    }
    for (final item in scanned) {
      byKey.putIfAbsent(item.stableKey, () => item);
    }
    for (final note in (wbNotes ?? _wbNotes)) {
      final wbItem = _wbNoteToItem(note);
      byKey[wbItem.stableKey] = wbItem;
    }
    return byKey.values.toList();
  }

  Future<void> _bootstrap() async {
    final folders = await MediaLibraryService.instance.loadFolders();
    final meta = await MediaLibraryService.instance.loadAllMeta();
    final wbNotes = await WhiteboardStorageService.loadNotes();
    final cached = await MediaLibraryService.instance.loadCachedIndex();
    final trash = await MediaLibraryService.instance.loadTrash();
    final gridPrefs = await MediaLibraryService.instance.loadGridModePrefs();
    final perm = await MediaLibraryBridge.instance.getStoragePermissionStatus();
    if (!mounted) return;
    setState(() {
      _folders = folders;
      _metaMap = meta;
      _wbNotes = wbNotes;
      _trashItems = trash;
      _gridModeByKind
        ..clear()
        ..addAll(gridPrefs);
      _perm = perm;
      _allItems = _mergeAll(scanned: cached, wbNotes: wbNotes);
      _initialLoaded = true;
    });
    if (MediaLibraryBridge.instance.isNativeAutoScanSupported) {
      if (cached.isEmpty) {
        unawaited(_scanStorage());
      } else {
        unawaited(_scanIncremental());
      }
    }
  }

  Future<void> _refreshPermissionAndScan() async {
    final perm = await MediaLibraryBridge.instance.getStoragePermissionStatus();
    if (!mounted) return;
    setState(() => _perm = perm);
    await _scanStorage();
  }

  Future<void> _scanIncremental() async {
    if (_scanning || !MediaLibraryBridge.instance.isNativeAutoScanSupported) {
      return;
    }
    final lastMs = await MediaLibraryService.instance.getLastIndexSyncMs();
    if (lastMs <= 0) {
      await _scanStorage();
      return;
    }
    final sinceMs = lastMs > 5000 ? lastMs - 5000 : 0;
    final delta = await MediaLibraryBridge.instance.scanMediaSince(sinceMs);
    if (!mounted) return;
    if (delta.isEmpty) return;

    final byKey = <String, MediaLibraryItem>{};
    for (final it in _allItems) {
      if (!it.isWhiteboard) byKey[it.stableKey] = it;
    }
    for (final it in delta) {
      byKey[it.stableKey] = it;
    }
    final wbNotes = await WhiteboardStorageService.loadNotes();
    final merged = _mergeAll(scanned: byKey.values.toList(), wbNotes: wbNotes);
    if (!mounted) return;
    setState(() {
      _wbNotes = wbNotes;
      _allItems = merged;
    });
    unawaited(MediaLibraryService.instance.saveCachedIndex(merged));
  }

  Future<void> _scanStorage() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final scanned = await MediaLibraryBridge.instance.scanAllDeviceMedia();
      final wbNotes = await WhiteboardStorageService.loadNotes();
      final merged = _mergeAll(scanned: scanned, wbNotes: wbNotes);
      if (!mounted) return;
      setState(() {
        _wbNotes = wbNotes;
        _allItems = merged;
      });
      unawaited(MediaLibraryService.instance.saveCachedIndex(merged));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _reloadMetaAndFolders() async {
    final folders = await MediaLibraryService.instance.loadFolders();
    final meta = await MediaLibraryService.instance.loadAllMeta();
    final wbNotes = await WhiteboardStorageService.loadNotes();
    final trash = await MediaLibraryService.instance.loadTrash();
    if (!mounted) return;
    setState(() {
      _folders = folders;
      _metaMap = meta;
      _wbNotes = wbNotes;
      _trashItems = trash;
      final nonWb = _allItems.where((it) => !it.isWhiteboard).toList();
      final byKey = <String, MediaLibraryItem>{};
      for (final it in nonWb) {
        byKey[it.stableKey] = it;
      }
      for (final n in wbNotes) {
        final wi = _wbNoteToItem(n);
        byKey[wi.stableKey] = wi;
      }
      _allItems = byKey.values.toList();
    });
  }

  Future<void> _launchDocumentScanner(
    AppStrings t,
    ScannerEntryMode mode,
  ) async {
    if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
      await launchFullAnyFileStudio(
        context,
        textDirection: t.textDirection,
        featureLabel: 'Document Scanner',
      );
      return;
    }
    final created = await Navigator.of(context).push<MediaLibraryItem>(
      MaterialPageRoute(
        builder: (_) => DocumentScannerScreen(initialMode: mode),
      ),
    );
    if (created == null || !mounted) return;
    if (kIsWeb) {
      MediaLibraryService.instance.rememberImportedItem(created);
      await _reloadMetaAndFolders();
      final byKey = <String, MediaLibraryItem>{};
      for (final item in MediaLibraryService.instance.importedItems) {
        byKey[item.stableKey] = item;
      }
      for (final item in _allItems) {
        byKey.putIfAbsent(item.stableKey, () => item);
      }
      if (mounted) {
        setState(() => _allItems = byKey.values.toList());
      }
    } else {
      MediaLibraryService.instance.rememberImportedItem(created);
      unawaited(_scanStorage());
    }
    if (!mounted) return;
    await openAnyMediaItem(context, created);
    if (mounted) {
      await _reloadMetaAndFolders();
    }
  }

  Future<void> _showOfficeTemplateSheet(AppStrings t, MediaKind kind) async {
    if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
      await launchFullAnyFileStudio(
        context,
        textDirection: t.textDirection,
        featureLabel: 'AnyFile Studio',
      );
      return;
    }
    final OfficeTemplateKind tKind = kind == MediaKind.excel
        ? OfficeTemplateKind.excel
        : (kind == MediaKind.word
            ? OfficeTemplateKind.word
            : OfficeTemplateKind.ppt);
    final accent = kind == MediaKind.excel
        ? const Color(0xFF047857)
        : (kind == MediaKind.word
            ? const Color(0xFF1D4ED8)
            : const Color(0xFFC2410C));
    final templates = OoxmlTemplates.forKind(tKind);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF14191F) : Colors.white;

    final chosen = await showModalBottomSheet<OfficeTemplateSpec>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  t.officeNewFileTitle,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  t.officeTemplatesSubtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: templates.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final spec = templates[i];
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        leading: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            i == 0
                                ? Icons.note_add_outlined
                                : MediaFormatMeta.icon(kind),
                            color: accent,
                            size: 21,
                          ),
                        ),
                        title: Text(
                          spec.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          spec.subtitle,
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                        onTap: () => Navigator.pop(ctx, spec),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    final bytes = chosen.buildBytes();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final tempItem = MediaLibraryItem(
      id: 'new_$nowMs',
      name: chosen.defaultFileName,
      path: '',
      contentUri: '',
      mimeType: MediaFormatMeta.defaultMimeType(chosen.defaultFileName, kind),
      sizeBytes: bytes.length,
      dateModifiedMs: nowMs,
      durationMs: 0,
      kind: kind,
      webBytes: bytes,
    );
    const meta = MediaItemMeta();
    final Widget screen = kind == MediaKind.excel
        ? ExcelStudioScreen(
            item: tempItem,
            initialMeta: meta,
            initialBytes: bytes,
            isNewUnsaved: true,
          )
        : (kind == MediaKind.word
            ? WordStudioScreen(
                item: tempItem,
                initialMeta: meta,
                initialBytes: bytes,
                isNewUnsaved: true,
              )
            : PptStudioScreen(
                item: tempItem,
                initialMeta: meta,
                initialBytes: bytes,
                isNewUnsaved: true,
              ));
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) {
      await _reloadMetaAndFolders();
    }
  }

  Future<void> _showCreateLauncherSheet(AppStrings t) async {
    if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
      await launchFullAnyFileStudio(
        context,
        textDirection: t.textDirection,
        featureLabel: 'AnyFile Studio',
      );
      return;
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF141D19) : Colors.white;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        t.scanMenuTitle,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: const Color(0xFF047857).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.document_scanner_rounded,
                        color: Color(0xFF047857),
                      ),
                    ),
                    title: Text(
                      t.scanMenuCamera,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      t.scanMenuCameraSub,
                      style: const TextStyle(fontSize: 12),
                    ),
                    onTap: () => Navigator.pop(ctx, 'camera'),
                  ),
                  const SizedBox(height: 4),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.photo_library_rounded,
                        color: Color(0xFF0284C7),
                      ),
                    ),
                    title: Text(
                      t.scanMenuGallery,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      t.scanMenuGallerySub,
                      style: const TextStyle(fontSize: 12),
                    ),
                    onTap: () => Navigator.pop(ctx, 'gallery'),
                  ),
                  const SizedBox(height: 4),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    leading: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.upload_file_rounded,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    title: Text(
                      t.scanMenuImport,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      t.scanMenuImportSub,
                      style: const TextStyle(fontSize: 12),
                    ),
                    onTap: () => Navigator.pop(ctx, 'import'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'camera') {
      await _launchDocumentScanner(t, ScannerEntryMode.camera);
    } else if (choice == 'gallery') {
      await _launchDocumentScanner(t, ScannerEntryMode.gallery);
    } else if (choice == 'import') {
      await _importFiles(t);
    }
  }

  Future<void> _importFiles(AppStrings t) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: true,
        withData: kIsWeb,
      );
      if (result == null || result.files.isEmpty) return;

      MediaLibraryItem? singleToOpen;
      int added = 0;
      for (final pf in result.files) {
        final name = pf.name;
        final kind = MediaFormatMeta.classify(name: name);
        final ext = MediaFormatMeta.extractExtension(name);
        final mime = MediaFormatMeta.defaultMimeType(name, kind);
        final key = (pf.path != null && pf.path!.isNotEmpty)
            ? pf.path!
            : 'imp_${DateTime.now().millisecondsSinceEpoch}_${pf.name}';
        final item = MediaLibraryItem(
          id: key,
          name: name,
          path: kIsWeb ? '' : (pf.path ?? ''),
          contentUri: '',
          mimeType: mime,
          extension: ext,
          sizeBytes: pf.size,
          dateModifiedMs: DateTime.now().millisecondsSinceEpoch,
          durationMs: 0,
          kind: kind,
          isInIbadiaDownloads:
              (pf.path ?? '').replaceAll('\\', '/').toLowerCase().contains('/download/ibadia/'),
          webBytes: pf.bytes,
        );
        MediaLibraryService.instance.rememberImportedItem(item);
        // If importing while inside a virtual folder, attach it automatically!
        if (_view == _HubView.folders && _activeFolderId != null) {
          final current = _metaMap[item.stableKey] ?? const MediaItemMeta();
          if (!current.folderIds.contains(_activeFolderId!)) {
            await MediaLibraryService.instance.setItemFolders(
              item.stableKey,
              [...current.folderIds, _activeFolderId!],
            );
          }
        }
        singleToOpen = item;
        added++;
      }

      await _reloadMetaAndFolders();
      final byKey = <String, MediaLibraryItem>{};
      for (final item in MediaLibraryService.instance.importedItems) {
        byKey[item.stableKey] = item;
      }
      for (final item in _allItems) {
        byKey.putIfAbsent(item.stableKey, () => item);
      }
      if (!mounted) return;
      setState(() => _allItems = byKey.values.toList());

      if (added == 1 && singleToOpen != null) {
        await openAnyMediaItem(context, singleToOpen);
        await _reloadMetaAndFolders();
      }
    } catch (_) {
      if (!mounted) return;
      showTopForegroundNotice(
        context,
        message: t.mediaOpenError,
        textDirection: t.textDirection,
      );
    }
  }

  MediaItemMeta _metaFor(MediaLibraryItem item) =>
      _metaMap[item.stableKey] ?? const MediaItemMeta();

  String _displayTitleFor(MediaLibraryItem item) {
    final c = _metaFor(item).customTitle;
    return (c != null && c.trim().isNotEmpty) ? c.trim() : item.name;
  }

  int _countForKind(MediaKind kind) =>
      _allItems.where((it) => it.kind == kind).length;

  int get _starredCount =>
      _allItems.where((it) => _metaFor(it).isStarred).length;

  int get _downloadsCount =>
      _allItems.where((it) => it.isInIbadiaDownloads).length;

  List<MediaLibraryItem> _sortItems(List<MediaLibraryItem> list) {
    final copy = List<MediaLibraryItem>.from(list);
    switch (_sortMode) {
      case _SortMode.name:
        copy.sort(
          (a, b) => _displayTitleFor(a)
              .toLowerCase()
              .compareTo(_displayTitleFor(b).toLowerCase()),
        );
        break;
      case _SortMode.size:
        copy.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
        break;
      case _SortMode.type:
        copy.sort(
          (a, b) => a.effectiveExtension.compareTo(b.effectiveExtension),
        );
        break;
      case _SortMode.recent:
        copy.sort((a, b) => b.dateModifiedMs.compareTo(a.dateModifiedMs));
        break;
    }
    return copy;
  }

  List<MediaLibraryItem> _currentItems() {
    final q = _searchQuery.trim().toLowerCase();
    Iterable<MediaLibraryItem> source = _allItems;

    if (q.isNotEmpty) {
      source = source.where((it) {
        return _displayTitleFor(it).toLowerCase().contains(q) ||
            it.name.toLowerCase().contains(q) ||
            it.effectiveExtension.contains(q);
      });
      return _sortItems(source.toList());
    }

    switch (_view) {
      case _HubView.starred:
        source = source.where((it) => _metaFor(it).isStarred);
        break;
      case _HubView.downloads:
        source = source.where((it) => it.isInIbadiaDownloads);
        break;
      case _HubView.kind:
        if (_activeKind != null) {
          source = source.where((it) => it.kind == _activeKind);
          if (_activeFolderChip != null && _activeFolderChip!.isNotEmpty) {
            source = source
                .where((it) => it.immediateFolderName == _activeFolderChip);
          }
        }
        break;
      case _HubView.folders:
        if (_activeFolderId == null) {
          return const [];
        }
        source = source
            .where((it) => _metaFor(it).folderIds.contains(_activeFolderId));
        break;
      case _HubView.trash:
      case _HubView.home:
        return const [];
    }
    return _sortItems(source.toList());
  }

  List<({String name, int count})> _folderChipsForActiveKind() {
    if (_view != _HubView.kind || _activeKind == null) return const [];
    final counts = <String, int>{};
    for (final it in _allItems) {
      if (it.kind != _activeKind) continue;
      final folder = it.immediateFolderName;
      if (folder.isEmpty) continue;
      counts[folder] = (counts[folder] ?? 0) + 1;
    }
    final list = counts.entries
        .map((e) => (name: e.key, count: e.value))
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return list.length > 12 ? list.sublist(0, 12) : list;
  }

  MediaFolder? _findFolder(String id) {
    for (final f in _folders) {
      if (f.id == id) return f;
    }
    return null;
  }

  void _clearSelection() {
    if (!_selectMode && _selectedKeys.isEmpty) return;
    setState(() {
      _selectMode = false;
      _selectedKeys.clear();
    });
  }

  void _toggleSelection(String key, {bool fromLongPress = false}) {
    if (fromLongPress) {
      unawaited(HapticFeedback.selectionClick());
    }
    setState(() {
      if (fromLongPress) {
        _selectMode = true;
      }
      if (_selectedKeys.contains(key)) {
        _selectedKeys.remove(key);
        if (_selectedKeys.isEmpty && !fromLongPress) {
          _selectMode = false;
        }
      } else {
        _selectedKeys.add(key);
      }
    });
  }

  void _toggleSelectAll(List<MediaLibraryItem> visible) {
    if (visible.isEmpty) return;
    final allSelected =
        visible.every((e) => _selectedKeys.contains(e.stableKey));
    setState(() {
      if (allSelected) {
        for (final it in visible) {
          _selectedKeys.remove(it.stableKey);
        }
      } else {
        _selectMode = true;
        for (final it in visible) {
          _selectedKeys.add(it.stableKey);
        }
      }
    });
  }

  List<MediaLibraryItem> _selectedItems(List<MediaLibraryItem> visible) {
    final seen = <String>{};
    final out = <MediaLibraryItem>[];
    for (final it in [...visible, ..._allItems]) {
      if (_selectedKeys.contains(it.stableKey) && seen.add(it.stableKey)) {
        out.add(it);
      }
    }
    return out;
  }

  Future<void> _bulkShareSelected(
    AppStrings t,
    List<MediaLibraryItem> visible,
  ) async {
    final selected = _selectedItems(visible)
        .where((e) => !e.isWhiteboard)
        .toList();
    if (selected.isEmpty) return;
    await shareMultipleMediaItems(selected);
    if (mounted) _clearSelection();
  }

  Future<void> _bulkTrashSelected(
    AppStrings t,
    List<MediaLibraryItem> visible,
  ) async {
    final selected = _selectedItems(visible);
    if (selected.isEmpty) return;
    final count = selected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.anyFileBulkTrashConfirmTitle(count)),
          content: Text(t.anyFileBulkTrashConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: Text(t.pdfClearConfirmCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.pop(dCtx, true),
              child: Text(t.anyFileMoveToTrash),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;

    int moved = 0;
    final removedKeys = <String>{};
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    List<TrashMediaItem> updatedTrash = _trashItems;

    for (int i = 0; i < selected.length; i++) {
      final item = selected[i];
      if (item.isWhiteboard) {
        if (item.whiteboardNoteId != null) {
          await WhiteboardStorageService.deleteNote(item.whiteboardNoteId!);
          removedKeys.add(item.stableKey);
          moved++;
        }
        continue;
      }
      if (kIsWeb) continue;
      final trashId = 'tr_${nowMs}_$i';
      final res = await MediaLibraryBridge.instance.moveFileToTrash(
        filePath: item.path.isNotEmpty ? item.path : null,
        contentUri: item.contentUri.isNotEmpty ? item.contentUri : null,
        trashId: trashId,
        originalName: item.name,
      );
      if (res['ok'] == true) {
        final entry = TrashMediaItem(
          id: trashId,
          originalName: item.name,
          originalPath: (res['originalPath'] as String?) ?? item.path,
          trashPath: (res['trashPath'] as String?) ?? '',
          mimeType: item.mimeType,
          extension: item.effectiveExtension,
          kind: item.kind,
          sizeBytes: item.sizeBytes,
          deletedAtMs: nowMs,
          metaSnapshot: _metaMap[item.stableKey],
        );
        updatedTrash = await MediaLibraryService.instance.addTrashItem(entry);
        removedKeys.add(item.stableKey);
        moved++;
      }
    }

    if (!mounted) return;
    final nextItems = _allItems
        .where((e) => !removedKeys.contains(e.stableKey))
        .toList();
    setState(() {
      _trashItems = updatedTrash;
      _allItems = nextItems;
      for (final k in removedKeys) {
        _thumbs.remove(k);
      }
      _selectMode = false;
      _selectedKeys.clear();
    });
    if (removedKeys.isNotEmpty) {
      unawaited(MediaLibraryService.instance.saveCachedIndex(nextItems));
      await _reloadMetaAndFolders();
    }
    if (!mounted) return;
    showTopForegroundNotice(
      context,
      message: moved > 0
          ? t.anyFileBulkTrashedNotice(moved)
          : t.anyFileTrashFailed,
      textDirection: t.textDirection,
      icon: moved > 0
          ? Icons.delete_outline_rounded
          : Icons.error_outline_rounded,
    );
  }

  void _navigateBackInHub() {
    if (_selectMode) {
      _clearSelection();
      return;
    }
    if (_searchQuery.isNotEmpty) {
      _searchCtrl.clear();
      setState(() => _searchQuery = '');
      return;
    }
    if (_view == _HubView.folders && _activeFolderId != null) {
      final current = _findFolder(_activeFolderId!);
      setState(() => _activeFolderId = current?.parentId);
      return;
    }
    if (_view != _HubView.home) {
      setState(() {
        _view = _HubView.home;
        _activeKind = null;
        _activeFolderChip = null;
        _activeFolderId = null;
        _selectMode = false;
        _selectedKeys.clear();
      });
    }
  }

  Future<void> _createFolder(AppStrings t, {String? parentId}) async {
    final name = await showMediaRenameDialog(
      context,
      strings: t,
      title: parentId != null ? t.anyFileNewSubfolder : t.mediaCreateFolder,
      currentName: '',
    );
    if (name == null || !mounted) return;
    final updated = await MediaLibraryService.instance
        .createFolder(name, parentId: parentId);
    if (!mounted) return;
    setState(() => _folders = updated);
  }

  Future<void> _renameFolder(AppStrings t, MediaFolder folder) async {
    final name = await showMediaRenameDialog(
      context,
      strings: t,
      title: t.mediaRenameFolder,
      currentName: folder.name,
    );
    if (name == null || !mounted) return;
    final updated =
        await MediaLibraryService.instance.renameFolder(folder.id, name);
    if (!mounted) return;
    setState(() => _folders = updated);
  }

  Future<void> _moveFolder(AppStrings t, MediaFolder folder) async {
    final dest = await showMoveFolderDialog(
      context,
      strings: t,
      allFolders: _folders,
      folderToMove: folder,
    );
    if (dest == null || !mounted) return;
    final updated = await MediaLibraryService.instance.moveFolder(
      folder.id,
      dest == '__ROOT__' ? null : dest,
    );
    if (!mounted) return;
    setState(() => _folders = updated);
  }

  Future<void> _deleteFolder(AppStrings t, MediaFolder folder) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.mediaDeleteFolder),
          content: Text(t.mediaDeleteFolderNote),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t.anyFileCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.whiteboardDeleteLabel),
            ),
          ],
        ),
      ),
    );
    if (confirm != true || !mounted) return;
    final updated = await MediaLibraryService.instance.deleteFolder(folder.id);
    final meta = await MediaLibraryService.instance.loadAllMeta();
    if (!mounted) return;
    setState(() {
      _folders = updated;
      _metaMap = meta;
      if (_activeFolderId == folder.id) {
        _activeFolderId = folder.parentId;
      }
    });
  }

  Future<void> _ensureThumb(MediaLibraryItem item) async {
    if (!item.isVideo && !item.isPdf && !item.isImage) return;
    final key = item.stableKey;
    if (_thumbs.containsKey(key) || _thumbInFlight.contains(key)) return;
    if (kIsWeb) {
      if (item.isImage && item.webBytes != null && item.webBytes!.isNotEmpty) {
        if (mounted) {
          setState(() => _thumbs[key] = Uint8List.fromList(item.webBytes!));
        }
      }
      return;
    }
    _thumbInFlight.add(key);
    try {
      final bytes = item.isVideo
          ? await MediaLibraryBridge.instance.getVideoThumbnail(item)
          : item.isImage
              ? await MediaLibraryBridge.instance.getImageThumbnail(item)
              : await MediaLibraryBridge.instance.getPdfThumbnail(item);
      if (mounted) {
        setState(() => _thumbs[key] = bytes);
      }
    } catch (_) {
      if (mounted) _thumbs[key] = null;
    } finally {
      _thumbInFlight.remove(key);
    }
  }

  String _currentTitle(AppStrings t) {
    if (_searchQuery.trim().isNotEmpty) return t.anyFileTitle;
    switch (_view) {
      case _HubView.home:
        return t.anyFileTitle;
      case _HubView.starred:
        return t.mediaTabStarred;
      case _HubView.downloads:
        return t.anyFileDownloads;
      case _HubView.trash:
        return t.anyFileTrashTitle;
      case _HubView.folders:
        if (_activeFolderId == null) return t.anyFileMyFolders;
        return _findFolder(_activeFolderId!)?.name ?? t.anyFileMyFolders;
      case _HubView.kind:
        return _activeKind != null
            ? MediaFormatMeta.label(_activeKind!, t)
            : t.anyFileTitle;
    }
  }

  Future<void> _renameFileItem(
    AppStrings t,
    MediaLibraryItem item,
    String currentTitle,
  ) async {
    if (item.isWhiteboard && item.whiteboardNoteId != null) {
      final next = await showMediaRenameDialog(
        context,
        strings: t,
        title: t.mediaRenameFile,
        currentName: currentTitle,
      );
      if (next != null) {
        await WhiteboardStorageService.renameNote(
          id: item.whiteboardNoteId!,
          newTitle: next,
        );
        await _reloadMetaAndFolders();
      }
      return;
    }

    final newFullName = await showLockedExtensionRenameDialog(
      context,
      strings: t,
      item: item,
      currentDisplayName: currentTitle,
    );
    if (newFullName == null || !mounted) return;

    if (kIsWeb || item.path.isEmpty) {
      await MediaLibraryService.instance
          .setCustomTitle(item.stableKey, newFullName);
      await _reloadMetaAndFolders();
      return;
    }

    final oldKey = item.stableKey;
    final res = await MediaLibraryBridge.instance.renameDeviceFile(
      filePath: item.path,
      contentUri: item.contentUri,
      newFullFileName: newFullName,
    );
    if (!mounted) return;
    if (res.renamed) {
      final updated = item.copyWith(
        name: res.newName.isNotEmpty ? res.newName : newFullName,
        path: res.newPath.isNotEmpty ? res.newPath : item.path,
        contentUri: res.contentUri.isNotEmpty ? res.contentUri : item.contentUri,
      );
      await MediaLibraryService.instance.migrateItemKey(oldKey, updated.stableKey);
      final meta = await MediaLibraryService.instance.loadAllMeta();
      final nextList = _allItems
          .map((e) => e.stableKey == oldKey ? updated : e)
          .toList();
      if (!mounted) return;
      setState(() {
        _metaMap = meta;
        _allItems = nextList;
        final cachedThumb = _thumbs.remove(oldKey);
        if (cachedThumb != null) _thumbs[updated.stableKey] = cachedThumb;
      });
      unawaited(MediaLibraryService.instance.saveCachedIndex(nextList));
      showTopForegroundNotice(
        context,
        message: t.anyFileRenamedOk,
        textDirection: t.textDirection,
        icon: Icons.check_circle_rounded,
      );
    } else if (res.fallbackMetaOnly) {
      await MediaLibraryService.instance
          .setCustomTitle(item.stableKey, newFullName);
      await _reloadMetaAndFolders();
      if (!mounted) return;
      showTopForegroundNotice(
        context,
        message: t.anyFileRenameFallbackMeta,
        textDirection: t.textDirection,
        icon: Icons.info_outline_rounded,
      );
    } else {
      showTopForegroundNotice(
        context,
        message: t.anyFileRenameFailed,
        textDirection: t.textDirection,
        icon: Icons.error_outline_rounded,
      );
    }
  }

  Future<void> _moveItemToTrash(AppStrings t, MediaLibraryItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.anyFileMoveToTrash),
          content: Text(t.anyFileMoveToTrashConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t.anyFileCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.anyFileMoveToTrash),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;

    final trashId = 'tr_${DateTime.now().millisecondsSinceEpoch}';
    final res = await MediaLibraryBridge.instance.moveFileToTrash(
      filePath: item.path.isNotEmpty ? item.path : null,
      contentUri: item.contentUri.isNotEmpty ? item.contentUri : null,
      trashId: trashId,
      originalName: item.name,
    );
    if (!mounted) return;
    if (res['ok'] != true) {
      showTopForegroundNotice(
        context,
        message: t.anyFileTrashFailed,
        textDirection: t.textDirection,
        icon: Icons.error_outline_rounded,
      );
      return;
    }

    final entry = TrashMediaItem(
      id: trashId,
      originalName: item.name,
      originalPath: (res['originalPath'] as String?) ?? item.path,
      trashPath: (res['trashPath'] as String?) ?? '',
      mimeType: item.mimeType,
      extension: item.effectiveExtension,
      kind: item.kind,
      sizeBytes: item.sizeBytes,
      deletedAtMs: DateTime.now().millisecondsSinceEpoch,
      metaSnapshot: _metaMap[item.stableKey],
    );
    final updatedTrash = await MediaLibraryService.instance.addTrashItem(entry);
    final nextItems =
        _allItems.where((e) => e.stableKey != item.stableKey).toList();
    if (!mounted) return;
    setState(() {
      _trashItems = updatedTrash;
      _allItems = nextItems;
      _thumbs.remove(item.stableKey);
    });
    unawaited(MediaLibraryService.instance.saveCachedIndex(nextItems));
    showTopForegroundNotice(
      context,
      message: t.anyFileMovedToTrash,
      textDirection: t.textDirection,
      icon: Icons.delete_outline_rounded,
    );
  }

  Future<void> _restoreTrashItem(AppStrings t, TrashMediaItem entry) async {
    final ok = await MediaLibraryBridge.instance.restoreFileFromTrash(
      trashPath: entry.trashPath,
      originalPath: entry.originalPath,
    );
    if (!mounted) return;
    if (!ok) {
      showTopForegroundNotice(
        context,
        message: t.anyFileRestoreFailed,
        textDirection: t.textDirection,
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    final updatedTrash =
        await MediaLibraryService.instance.removeTrashItem(entry.id);
    if (entry.metaSnapshot != null && entry.originalPath.isNotEmpty) {
      await MediaLibraryService.instance.updateMeta(
        entry.originalPath,
        (_) => entry.metaSnapshot!,
      );
    }
    final meta = await MediaLibraryService.instance.loadAllMeta();
    if (!mounted) return;
    setState(() {
      _trashItems = updatedTrash;
      _metaMap = meta;
    });
    unawaited(_scanStorage());
    showTopForegroundNotice(
      context,
      message: t.anyFileRestoredNotice,
      textDirection: t.textDirection,
      icon: Icons.restore_from_trash_rounded,
    );
  }

  Future<void> _deleteTrashPermanently(
    AppStrings t,
    TrashMediaItem entry,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.anyFileDeletePermanently),
          content: Text(t.anyFileDeletePermConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t.anyFileCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.anyFileDeletePermanently),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;

    await MediaLibraryBridge.instance.deleteTrashedFile(entry.trashPath);
    if (entry.originalPath.isNotEmpty) {
      await MediaLibraryService.instance.removeItemData(entry.originalPath);
    }
    final updatedTrash =
        await MediaLibraryService.instance.removeTrashItem(entry.id);
    if (!mounted) return;
    setState(() => _trashItems = updatedTrash);
    showTopForegroundNotice(
      context,
      message: t.anyFileDeletedPermanently,
      textDirection: t.textDirection,
      icon: Icons.delete_forever_rounded,
    );
  }

  Future<void> _emptyTrash(AppStrings t) async {
    if (_trashItems.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.anyFileEmptyTrashBtn),
          content: Text(t.anyFileEmptyTrashConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t.anyFileCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.anyFileEmptyTrashBtn),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;

    for (final entry in _trashItems) {
      await MediaLibraryBridge.instance.deleteTrashedFile(entry.trashPath);
      if (entry.originalPath.isNotEmpty) {
        await MediaLibraryService.instance.removeItemData(entry.originalPath);
      }
    }
    await MediaLibraryService.instance.saveTrash(const []);
    if (!mounted) return;
    setState(() => _trashItems = []);
    showTopForegroundNotice(
      context,
      message: t.anyFileDeletedPermanently,
      textDirection: t.textDirection,
      icon: Icons.delete_sweep_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final isSearching = _searchQuery.trim().isNotEmpty;
    final visibleItems = _view == _HubView.trash ? const <MediaLibraryItem>[] : _currentItems();
    final hasSelectableList =
        _view != _HubView.trash && (isSearching || _view != _HubView.home) && visibleItems.isNotEmpty;
    final allVisibleSelected = visibleItems.isNotEmpty &&
        visibleItems.every((e) => _selectedKeys.contains(e.stableKey));
    final selectedRealItems = _selectedItems(visibleItems);
    final canBulkShare = selectedRealItems.any((e) => !e.isWhiteboard);
    final canBulkDelete =
        selectedRealItems.isNotEmpty && (!kIsWeb || selectedRealItems.any((e) => e.isWhiteboard));
    final canPopHub = _selectMode || isSearching || _view != _HubView.home;

    return PopScope(
      canPop: !canPopHub,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && canPopHub) _navigateBackInHub();
      },
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          appBar: _selectMode
              ? AppBar(
                  backgroundColor: headerBg,
                  foregroundColor: Colors.white,
                  leading: IconButton(
                    tooltip: t.anyFileClearSelection,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: _clearSelection,
                  ),
                  title: Text(
                    t.anyFileSelectedCount(_selectedKeys.length),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  actions: [
                    IconButton(
                      tooltip: allVisibleSelected
                          ? t.anyFileClearSelection
                          : t.anyFileSelectAll,
                      icon: Icon(
                        allVisibleSelected
                            ? Icons.deselect_rounded
                            : Icons.select_all_rounded,
                      ),
                      onPressed: () => _toggleSelectAll(visibleItems),
                    ),
                    IconButton(
                      tooltip: t.share,
                      icon: const Icon(Icons.share_rounded),
                      onPressed: canBulkShare
                          ? () => unawaited(_bulkShareSelected(t, visibleItems))
                          : null,
                    ),
                    IconButton(
                      tooltip: t.anyFileMoveToTrash,
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: canBulkDelete
                          ? () => unawaited(_bulkTrashSelected(t, visibleItems))
                          : null,
                    ),
                  ],
                )
              : AppBar(
                  backgroundColor: headerBg,
                  foregroundColor: Colors.white,
                  leading: canPopHub
                      ? IconButton(
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: _navigateBackInHub,
                        )
                      : null,
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _currentTitle(t),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (_view == _HubView.home && !isSearching)
                        Text(
                          t.anyFileFormatStrip,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Colors.white.withValues(alpha: 0.8),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                  actions: [
                    if (_view == _HubView.kind &&
                        _isGridCapableKind(_activeKind) &&
                        !isSearching)
                      IconButton(
                        tooltip: _isGridActiveForCurrent()
                            ? t.anyFileListViewTooltip
                            : t.anyFileGridViewTooltip,
                        icon: Icon(
                          _isGridActiveForCurrent()
                              ? Icons.view_list_rounded
                              : Icons.grid_view_rounded,
                        ),
                        onPressed: () {
                          final kind = _activeKind;
                          if (kind == null) return;
                          final nextVal = !(_gridModeByKind[kind] ??
                              (kind == MediaKind.video ||
                                  kind == MediaKind.image));
                          setState(() {
                            _gridModeByKind[kind] = nextVal;
                          });
                          unawaited(
                            MediaLibraryService.instance.saveGridModePref(
                              kind,
                              nextVal,
                            ),
                          );
                        },
                      ),
                    if (hasSelectableList)
                      IconButton(
                        tooltip: t.anyFileSelectLabel,
                        icon: const Icon(Icons.checklist_rounded),
                        onPressed: () => setState(() => _selectMode = true),
                      ),
                    if (_view == _HubView.trash && _trashItems.isNotEmpty && !isSearching)
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Colors.white),
                        onPressed: () => unawaited(_emptyTrash(t)),
                        icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                        label: Text(
                          t.anyFileEmptyTrashBtn,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    if (_view != _HubView.trash &&
                        MediaLibraryBridge.instance.isNativeAutoScanSupported)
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
                        onPressed: _scanning ? null : () => unawaited(_scanStorage()),
                      ),
                    if (_view == _HubView.home && !isSearching)
                      const AppSuiteHeaderButton(),
                    if (_view == _HubView.home &&
                        !isSearching &&
                        AppFlavorConfig.active == AppFlavor.anyfile)
                      Builder(
                        builder: (drawerCtx) => IconButton(
                          tooltip: t.settings,
                          icon: const Icon(
                            Icons.settings_rounded,
                            color: Colors.white,
                          ),
                          onPressed: () =>
                              Scaffold.of(drawerCtx).openEndDrawer(),
                        ),
                      ),
                  ],
                ),
          endDrawer: AppFlavorConfig.active == AppFlavor.anyfile
              ? const CompactSettingsDrawer(scope: SettingsScope.standalone)
              : null,
          floatingActionButton: (_selectMode || isSearching)
              ? null
              : (_view == _HubView.kind &&
                      (_activeKind == MediaKind.excel ||
                          _activeKind == MediaKind.word ||
                          _activeKind == MediaKind.ppt))
                  ? FloatingActionButton(
                      heroTag: 'anyfile_office_template_fab',
                      tooltip: t.officeNewFileTitle,
                      backgroundColor: _activeKind == MediaKind.excel
                          ? const Color(0xFF047857)
                          : (_activeKind == MediaKind.word
                              ? const Color(0xFF1D4ED8)
                              : const Color(0xFFC2410C)),
                      foregroundColor: Colors.white,
                      onPressed: () => unawaited(
                        _showOfficeTemplateSheet(t, _activeKind!),
                      ),
                      child: const Icon(Icons.add_rounded, size: 28),
                    )
              : (_view == _HubView.kind && _activeKind == MediaKind.pdf)
                  ? FloatingActionButton(
                      heroTag: 'anyfile_pdf_create_launcher_fab',
                      tooltip: t.scanMenuTitle,
                      backgroundColor: const Color(0xFF047857),
                      foregroundColor: Colors.white,
                      onPressed: () => unawaited(_showCreateLauncherSheet(t)),
                      child: const Icon(Icons.add_rounded, size: 28),
                    )
                  : _view == _HubView.folders
                      ? FloatingActionButton.extended(
                          heroTag: 'anyfile_new_folder_fab',
                          backgroundColor: headerBg,
                          foregroundColor: Colors.white,
                          icon: const Icon(Icons.create_new_folder_rounded),
                          label: Text(
                            _activeFolderId != null
                                ? t.anyFileNewSubfolder
                                : t.mediaCreateFolder,
                          ),
                          onPressed: () => unawaited(
                            _createFolder(t, parentId: _activeFolderId),
                          ),
                        )
                      : null,
          body: !_initialLoaded
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    // Global Search Bar
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        decoration: InputDecoration(
                          hintText: t.anyFileAllSearchHint,
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          isDense: true,
                          filled: true,
                          fillColor: cs.surfaceContainerHighest
                              .withValues(alpha: isDark ? 0.35 : 0.55),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),

                    // Permission / Web Notice Banner
                    if (_view == _HubView.home && !isSearching) ...[
                      if (MediaLibraryBridge.instance.isNativeAutoScanSupported &&
                          _perm.needsAllFilesAccess &&
                          !_perm.granted)
                        _PermissionBanner(
                          strings: t,
                          onGrant: () async {
                            _waitingForPerm = true;
                            await MediaLibraryBridge.instance
                                .requestAllFilesAccess();
                          },
                        )
                      else if (kIsWeb)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.info_outline_rounded,
                                    size: 18, color: cs.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    t.anyFileWebHint,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: cs.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],

                    Expanded(
                      child: isSearching
                          ? _buildItemsList(t, _currentItems())
                          : _view == _HubView.home
                              ? _buildHomeHub(t)
                              : _view == _HubView.folders
                                  ? _buildNestedFoldersView(t)
                                  : _view == _HubView.trash
                                      ? _buildTrashView(t)
                                      : _buildItemsList(t, _currentItems()),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildHomeHub(AppStrings t) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final width = MediaQuery.sizeOf(context).width;
    // Compact 3-column tiles on phones, 4 on tablet, 5 on desktop.
    final int cols = width >= 900 ? 5 : (width >= 600 ? 4 : 3);

    return RefreshIndicator(
      onRefresh: _scanStorage,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
        children: [
          // Slim Priority Row: Starred & My Folders
          Row(
            children: [
              Expanded(
                child: _HeroTile(
                  icon: Icons.star_rounded,
                  title: t.mediaTabStarred,
                  subtitle: '$_starredCount ${t.mediaAllItemsCount}',
                  accent: const Color(0xFFD97706),
                  onTap: () => setState(() => _view = _HubView.starred),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HeroTile(
                  icon: Icons.folder_copy_rounded,
                  title: t.anyFileMyFolders,
                  subtitle: '${_folders.length} ${t.anyFileSubfoldersCount}',
                  accent: const Color(0xFF047857),
                  onTap: () => setState(() {
                    _view = _HubView.folders;
                    _activeFolderId = null;
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Single-Line Ibadia Downloads + Trash Row
          Row(
            children: [
              Expanded(
                flex: kIsWeb ? 1 : 6,
                child: Material(
                  color: isDark
                      ? const Color(0xFF15201D)
                      : const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _view = _HubView.downloads),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF047857)
                              .withValues(alpha: 0.32),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: const Color(0xFF047857)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.download_for_offline_rounded,
                              color: Color(0xFF047857),
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${t.anyFileDownloads} • $_downloadsCount',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.2,
                                fontWeight: FontWeight.w800,
                                color: cs.onSurface,
                              ),
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 17),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (!kIsWeb) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Material(
                    color: isDark
                        ? const Color(0xFF1F1616)
                        : const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _view = _HubView.trash),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFFDC2626)
                                .withValues(alpha: 0.28),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: const Color(0xFFDC2626)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFDC2626),
                                size: 16,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '${t.anyFileTrashTitle} • ${_trashItems.length}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w800,
                                  color: cs.onSurface,
                                ),
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded, size: 17),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),

          // Compact 3-column Format Grid (7 formats + Whiteboard = 8 tiles)
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: width >= 600 ? 1.15 : 1.06,
            ),
            itemCount: MediaFormatMeta.allKinds.length,
            itemBuilder: (_, i) {
              final kind = MediaFormatMeta.allKinds[i];
              final accent = MediaFormatMeta.accent(kind);
              final count = _countForKind(kind);
              return _FormatTile(
                icon: MediaFormatMeta.icon(kind),
                title: MediaFormatMeta.label(kind, t),
                countText: '$count',
                accent: accent,
                onTap: () => setState(() {
                  _view = _HubView.kind;
                  _activeKind = kind;
                  _activeFolderChip = null;
                }),
              );
            },
          ),
          const SizedBox(height: 12),

          // Compact Utility Row: Import, New Whiteboard Note, Rescan
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  onPressed: () => unawaited(_importFiles(t)),
                  icon: const Icon(Icons.upload_file_rounded, size: 17),
                  label: Text(
                    t.mediaImportFiles,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const WhiteboardScreen(),
                      ),
                    );
                    await _reloadMetaAndFolders();
                  },
                  icon: const Icon(Icons.draw_rounded, size: 17),
                  label: Text(
                    t.anyFileNewNote,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ),
              if (MediaLibraryBridge.instance.isNativeAutoScanSupported) ...[
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: t.mediaRescan,
                  onPressed: _scanning ? null : () => unawaited(_scanStorage()),
                  icon: const Icon(Icons.sync_rounded, size: 18),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNestedFoldersView(AppStrings t) {
    final cs = Theme.of(context).colorScheme;
    final crumbs =
        MediaLibraryService.instance.breadcrumbsFor(_folders, _activeFolderId);
    final childFolders =
        MediaLibraryService.instance.childrenOf(_folders, _activeFolderId);
    final folderItems = _currentItems();

    return Column(
      children: [
        // Breadcrumbs bar
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            children: [
              ActionChip(
                avatar: const Icon(Icons.home_work_outlined, size: 16),
                label: Text(t.anyFileMyFolders),
                onPressed: () => setState(() => _activeFolderId = null),
              ),
              for (final c in crumbs) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Center(child: Icon(Icons.chevron_right_rounded, size: 18)),
                ),
                ActionChip(
                  label: Text(c.name),
                  onPressed: () => setState(() => _activeFolderId = c.id),
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: childFolders.isEmpty && folderItems.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.folder_open_rounded,
                          size: 56,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.45),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _activeFolderId == null
                              ? t.mediaNoFolders
                              : t.anyFileEmptyFolder,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 90),
                  children: [
                    // Subfolders
                    ...childFolders.map((folder) {
                      final subCount = MediaLibraryService.instance
                          .childrenOf(_folders, folder.id)
                          .length;
                      final fileCount = _allItems
                          .where(
                            (it) => _metaFor(it).folderIds.contains(folder.id),
                          )
                          .length;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: ListTile(
                          leading: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: const Color(0xFF047857)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.folder_rounded,
                              color: Color(0xFF047857),
                            ),
                          ),
                          title: Text(
                            folder.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '$subCount ${t.anyFileSubfoldersCount} • $fileCount ${t.mediaAllItemsCount}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onTap: () =>
                              setState(() => _activeFolderId = folder.id),
                          trailing: PopupMenuButton<String>(
                            onSelected: (act) {
                              if (act == 'rename') {
                                unawaited(_renameFolder(t, folder));
                              } else if (act == 'move') {
                                unawaited(_moveFolder(t, folder));
                              } else if (act == 'delete') {
                                unawaited(_deleteFolder(t, folder));
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'rename',
                                child: Text(t.mediaRenameFolder),
                              ),
                              PopupMenuItem(
                                value: 'move',
                                child: Text(t.anyFileMoveFolder),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(t.mediaDeleteFolder),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                    if (childFolders.isNotEmpty && folderItems.isNotEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Divider(height: 1),
                      ),
                    // Mixed-format files inside active folder
                    ...folderItems.map((item) => _buildFileCard(t, item)),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildTrashView(AppStrings t) {
    final cs = Theme.of(context).colorScheme;
    if (_trashItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.delete_outline_rounded,
                size: 56,
                color: cs.onSurfaceVariant.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 10),
              Text(
                t.anyFileTrashEmptyState,
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
      itemCount: _trashItems.length,
      itemBuilder: (_, i) {
        final entry = _trashItems[i];
        final accent = MediaFormatMeta.accent(entry.kind);
        final dt = DateTime.fromMillisecondsSinceEpoch(entry.deletedAtMs);
        final dateStr =
            '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    MediaFormatMeta.icon(entry.kind),
                    color: accent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.originalName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${entry.formattedSize} • $dateStr',
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        '${t.anyFileTrashOriginalLocation}: ${entry.originalFolderLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: t.anyFileRestoreBtn,
                  icon: const Icon(
                    Icons.restore_from_trash_rounded,
                    color: Color(0xFF047857),
                    size: 21,
                  ),
                  onPressed: () => unawaited(_restoreTrashItem(t, entry)),
                ),
                IconButton(
                  tooltip: t.anyFileDeletePermanently,
                  icon: const Icon(
                    Icons.delete_forever_rounded,
                    color: Color(0xFFDC2626),
                    size: 21,
                  ),
                  onPressed: () => unawaited(_deleteTrashPermanently(t, entry)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildItemsList(AppStrings t, List<MediaLibraryItem> items) {
    final cs = Theme.of(context).colorScheme;
    final folderChips = _view == _HubView.kind && _searchQuery.trim().isEmpty
        ? _folderChipsForActiveKind()
        : const <({String name, int count})>[];
    return Column(
      children: [
        if (folderChips.length >= 2)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    visualDensity: VisualDensity.compact,
                    selected: _activeFolderChip == null,
                    label: Text(
                      t.anyFileAllFoldersChip,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onSelected: (_) => setState(() => _activeFolderChip = null),
                  ),
                ),
                for (final chip in folderChips)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      visualDensity: VisualDensity.compact,
                      selected: _activeFolderChip == chip.name,
                      label: Text(
                        '${chip.name} (${chip.count})',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onSelected: (sel) => setState(
                        () => _activeFolderChip = sel ? chip.name : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        // Sort bar + count
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
          child: Row(
            children: [
              Text(
                '${items.length} ${t.mediaAllItemsCount}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              PopupMenuButton<_SortMode>(
                initialValue: _sortMode,
                onSelected: (m) => setState(() => _sortMode = m),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: _SortMode.recent,
                    child: Text(t.mediaSortRecent),
                  ),
                  PopupMenuItem(
                    value: _SortMode.name,
                    child: Text(t.mediaSortName),
                  ),
                  PopupMenuItem(
                    value: _SortMode.size,
                    child: Text(t.mediaSortSize),
                  ),
                  PopupMenuItem(
                    value: _SortMode.type,
                    child: Text(t.mediaSortType),
                  ),
                ],
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sort_rounded, size: 17, color: cs.primary),
                    const SizedBox(width: 4),
                    Text(
                      switch (_sortMode) {
                        _SortMode.recent => t.mediaSortRecent,
                        _SortMode.name => t.mediaSortName,
                        _SortMode.size => t.mediaSortSize,
                        _SortMode.type => t.mediaSortType,
                      },
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      t.anyFileNoFilesInCategory,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ),
                )
              : _isGridActiveForCurrent()
                  ? _buildPinchableMediaGrid(t, items)
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 2, 14, 24),
                      itemCount: items.length,
                      itemBuilder: (_, i) => _buildFileCard(t, items[i]),
                    ),
        ),
      ],
    );
  }

  Widget _buildPinchableMediaGrid(AppStrings t, List<MediaLibraryItem> items) {
    final kind = _activeKind ?? MediaKind.image;
    final width = MediaQuery.sizeOf(context).width;
    final cols = _gridColsFor(kind, width);
    final gap = cols >= 6 ? 3.0 : (cols >= 4 ? 4.0 : 6.0);
    final padH = cols >= 6 ? 4.0 : 8.0;
    final isPureImage = kind == MediaKind.image;
    final aspectRatio = isPureImage ? 1.0 : (cols >= 7 ? 0.72 : 0.79);
    const padTop = 4.0;

    void handleSweepAt(Offset globalPos) {
      if (!_selectMode || !_isSweepCapableKind(kind)) return;
      final box =
          _gridViewportKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) return;
      final local = box.globalToLocal(globalPos);
      if (local.dx < 0 || local.dx > box.size.width || local.dy < 0 || local.dy > box.size.height) {
        return;
      }
      final availW = box.size.width - (padH * 2) - (gap * (cols - 1));
      if (availW <= 0) return;
      final cellW = availW / cols;
      final cellH = cellW / aspectRatio;
      final colF = (local.dx - padH) / (cellW + gap);
      final scrollOff = _gridScrollCtrl.hasClients ? _gridScrollCtrl.offset : 0.0;
      final rowF = (local.dy + scrollOff - padTop) / (cellH + gap);
      final col = colF.floor();
      final row = rowF.floor();
      if (col < 0 || col >= cols || row < 0) return;
      final idx = row * cols + col;
      if (idx < 0 || idx >= items.length) return;
      final key = items[idx].stableKey;
      if (_sweepVisitedKeys.add(key)) {
        unawaited(HapticFeedback.selectionClick());
        setState(() {
          if (_selectedKeys.contains(key)) {
            _selectedKeys.remove(key);
          } else {
            _selectedKeys.add(key);
          }
        });
      }
    }

    return Stack(
      children: [
        Listener(
          onPointerDown: (e) {
            _gridPointerPositions[e.pointer] = e.position;
            if (_gridPointerPositions.length == 2) {
              _sweepCandidate = false;
              _sweepLockedScroll = false;
              _sweepVisitedKeys.clear();
              final pts = _gridPointerPositions.values.toList();
              _gridPinchStartDist = (pts[0] - pts[1]).distance;
              _gridPinchStartCols = _gridColsFor(kind, width);
              if (!_gridPinching) {
                setState(() => _gridPinching = true);
              }
            } else if (_gridPointerPositions.length == 1 &&
                _selectMode &&
                _isSweepCapableKind(kind)) {
              _sweepCandidate = true;
              _sweepStartGlobal = e.position;
              _sweepVisitedKeys.clear();
            }
          },
          onPointerMove: (e) {
            if (!_gridPointerPositions.containsKey(e.pointer)) return;
            _gridPointerPositions[e.pointer] = e.position;
            if (_gridPointerPositions.length == 2 &&
                _gridPinchStartDist > 12.0) {
              final pts = _gridPointerPositions.values.toList();
              final curDist = (pts[0] - pts[1]).distance;
              if (curDist > 12.0) {
                final ratio = curDist / _gridPinchStartDist;
                final nextCols =
                    (_gridPinchStartCols / ratio).round().clamp(1, 8);
                final currentCols = _gridColsFor(kind, width);
                if (nextCols != currentCols) {
                  unawaited(HapticFeedback.selectionClick());
                  setState(() {
                    _gridColsByKind[kind] = nextCols;
                    _showGridColsBadge = true;
                  });
                }
                _flashGridColsBadge();
              }
            } else if (_gridPointerPositions.length == 1 &&
                _selectMode &&
                _isSweepCapableKind(kind)) {
              if (!_sweepLockedScroll && _sweepCandidate) {
                final delta = e.position - _sweepStartGlobal;
                if (delta.dx.abs() >= 12.0 &&
                    delta.dx.abs() >= delta.dy.abs() * 0.75) {
                  setState(() => _sweepLockedScroll = true);
                  handleSweepAt(_sweepStartGlobal);
                  handleSweepAt(e.position);
                } else if (delta.dy.abs() >= 22.0 &&
                    delta.dy.abs() > delta.dx.abs() * 1.4) {
                  // Clear vertical scroll intent; cancel sweep for this stroke
                  _sweepCandidate = false;
                }
              } else if (_sweepLockedScroll) {
                handleSweepAt(e.position);
              }
            }
          },
          onPointerUp: (e) {
            _gridPointerPositions.remove(e.pointer);
            if (_gridPointerPositions.length < 2 && _gridPinching) {
              setState(() => _gridPinching = false);
            }
            if (_gridPointerPositions.isEmpty) {
              _sweepCandidate = false;
              _sweepVisitedKeys.clear();
              if (_sweepLockedScroll) {
                setState(() => _sweepLockedScroll = false);
              }
            }
          },
          onPointerCancel: (e) {
            _gridPointerPositions.remove(e.pointer);
            if (_gridPointerPositions.length < 2 && _gridPinching) {
              setState(() => _gridPinching = false);
            }
            if (_gridPointerPositions.isEmpty) {
              _sweepCandidate = false;
              _sweepVisitedKeys.clear();
              if (_sweepLockedScroll) {
                setState(() => _sweepLockedScroll = false);
              }
            }
          },
          child: KeyedSubtree(
            key: _gridViewportKey,
            child: GridView.builder(
              controller: _gridScrollCtrl,
              physics: (_gridPinching || _sweepLockedScroll)
                  ? const NeverScrollableScrollPhysics()
                  : const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(padH, padTop, padH, 28),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: gap,
                mainAxisSpacing: gap,
                childAspectRatio: aspectRatio,
              ),
              itemCount: items.length,
              itemBuilder: (_, i) => _buildMediaGridTile(t, items[i], cols),
            ),
          ),
        ),
        if (_selectMode && _isSweepCapableKind(kind))
          Positioned(
            bottom: 10,
            left: 16,
            right: 16,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    t.anyFileSweepToggleHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_showGridColsBadge)
          Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: const Color(0xFF6EE7B7).withValues(alpha: 0.55),
                    ),
                  ),
                  child: Text(
                    t.anyFileGridColsBadge(cols),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMediaGridTile(
    AppStrings t,
    MediaLibraryItem item,
    int cols,
  ) {
    final meta = _metaFor(item);
    final accent = MediaFormatMeta.accent(item.kind);
    final thumb = _thumbs[item.stableKey];
    final isSelected = _selectedKeys.contains(item.stableKey);
    final radius = cols >= 6 ? 4.0 : (cols >= 4 ? 8.0 : 12.0);
    final duration = item.isVideo ? item.formattedDuration : '';
    final isPureImage = item.isImage;
    final cs = Theme.of(context).colorScheme;
    final title = _displayTitleFor(item);
    final ext = item.effectiveExtension.toUpperCase();

    if ((item.isVideo || item.isImage || item.isPdf) &&
        !_thumbs.containsKey(item.stableKey)) {
      unawaited(_ensureThumb(item));
    }

    final previewBox = Stack(
      fit: StackFit.expand,
      children: [
        if (thumb != null && thumb.isNotEmpty)
          Image.memory(
            thumb,
            fit: BoxFit.cover,
            gaplessPlayback: true,
          )
        else
          Container(
            color: accent.withValues(alpha: 0.14),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  MediaFormatMeta.icon(item.kind),
                  color: accent.withValues(alpha: 0.85),
                  size: cols >= 7 ? 16 : (cols >= 5 ? 22 : 30),
                ),
                if (ext.isNotEmpty && cols <= 5 && !item.isVideo && !item.isImage)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      ext,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: accent,
                        fontSize: cols >= 4 ? 8.5 : 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (duration.isNotEmpty && cols <= 7)
          Positioned(
            right: cols >= 5 ? 2 : 5,
            bottom: cols >= 5 ? 2 : 5,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: cols >= 5 ? 3 : 5,
                vertical: cols >= 5 ? 1 : 2,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.68),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                duration,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: cols >= 6 ? 7.5 : (cols >= 4 ? 9.0 : 10.5),
                  fontWeight: FontWeight.w700,
                  height: 1.05,
                ),
              ),
            ),
          ),
        if (isSelected)
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF047857).withValues(alpha: 0.28),
              border: Border.all(
                color: const Color(0xFF047857),
                width: cols >= 6 ? 2.0 : 2.8,
              ),
              borderRadius: BorderRadius.circular(radius),
            ),
          ),
        if (_selectMode)
          Positioned(
            top: cols >= 6 ? 2 : 5,
            right: cols >= 6 ? 2 : 5,
            child: Container(
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF047857)
                    : Colors.black.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
              padding: const EdgeInsets.all(1.5),
              child: Icon(
                isSelected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: Colors.white,
                size: cols >= 6 ? 13 : 19,
              ),
            ),
          ),
      ],
    );

    if (isPureImage) {
      return Material(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onLongPress: () =>
              _toggleSelection(item.stableKey, fromLongPress: true),
          onTap: () async {
            if (_selectMode) {
              _toggleSelection(item.stableKey);
              return;
            }
            await openAnyMediaItem(
              context,
              item,
              meta: meta,
              queue: _currentItems(),
              initialThumbnail: _thumbs[item.stableKey],
              thumbsMap: _thumbs,
            );
            await _reloadMetaAndFolders();
          },
          child: previewBox,
        ),
      );
    }

    final fontSize = cols >= 7 ? 7.5 : (cols >= 5 ? 8.5 : (cols >= 4 ? 9.5 : 10.5));
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onLongPress: () =>
            _toggleSelection(item.stableKey, fromLongPress: true),
        onTap: () async {
          if (_selectMode) {
            _toggleSelection(item.stableKey);
            return;
          }
          await openAnyMediaItem(
            context,
            item,
            meta: meta,
            queue: _currentItems(),
            initialThumbnail: _thumbs[item.stableKey],
            thumbsMap: _thumbs,
          );
          await _reloadMetaAndFolders();
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: previewBox,
              ),
            ),
            SizedBox(height: cols >= 6 ? 2 : 3),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: cols >= 6 ? 1 : 2),
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  color: isSelected
                      ? const Color(0xFF047857)
                      : cs.onSurface.withValues(alpha: 0.9),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileCard(AppStrings t, MediaLibraryItem item) {
    final meta = _metaFor(item);
    final accent = MediaFormatMeta.accent(item.kind);
    final title = _displayTitleFor(item);
    final ext = item.effectiveExtension.toUpperCase();
    final thumb = _thumbs[item.stableKey];
    final cs = Theme.of(context).colorScheme;

    final isSelected = _selectedKeys.contains(item.stableKey);

    if ((item.isVideo || item.isPdf || item.isImage) &&
        !_thumbs.containsKey(item.stableKey)) {
      unawaited(_ensureThumb(item));
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: isSelected
          ? const Color(0xFF047857).withValues(alpha: 0.12)
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: isSelected
            ? const BorderSide(color: Color(0xFF047857), width: 1.4)
            : BorderSide.none,
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        leading: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: thumb != null && thumb.isNotEmpty
              ? Image.memory(thumb, fit: BoxFit.cover, gaplessPlayback: true)
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(MediaFormatMeta.icon(item.kind), color: accent, size: 22),
                    if (ext.isNotEmpty)
                      Text(
                        ext.length > 4 ? ext.substring(0, 4) : ext,
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                  ],
                ),
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              [
                if (ext.isNotEmpty) ext,
                item.formattedSize,
                if (item.formattedDuration.isNotEmpty) item.formattedDuration,
                if (item.isInIbadiaDownloads) 'Ibadia',
              ].join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5),
            ),
            if (!item.isWhiteboard)
              Row(
                children: [
                  Icon(
                    Icons.folder_outlined,
                    size: 12,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 3),
                  Expanded(
                    child: Text(
                      item.folderLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
        onLongPress: () => _toggleSelection(item.stableKey, fromLongPress: true),
        onTap: () async {
          if (_selectMode) {
            _toggleSelection(item.stableKey);
            return;
          }
          await openAnyMediaItem(
            context,
            item,
            meta: meta,
            queue: _currentItems(),
            initialThumbnail: _thumbs[item.stableKey],
            thumbsMap: _thumbs,
          );
          await _reloadMetaAndFolders();
        },
        trailing: _selectMode
            ? Icon(
                isSelected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: isSelected
                    ? const Color(0xFF047857)
                    : cs.onSurfaceVariant,
                size: 24,
              )
            : Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(
                meta.isStarred
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
                color: meta.isStarred ? const Color(0xFFFACC15) : null,
                size: 21,
              ),
              onPressed: () async {
                final updated = await confirmUnstarAndToggle(
                  context,
                  strings: t,
                  itemKey: item.stableKey,
                  currentlyStarred: meta.isStarred,
                );
                if (updated != null && mounted) {
                  setState(() => _metaMap[item.stableKey] = updated);
                }
              },
            ),
            PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              onSelected: (act) async {
                if (act == 'open_wb') {
                  await openAnyMediaItem(context, item, meta: meta);
                  await _reloadMetaAndFolders();
                } else if (act == 'info') {
                  await showMediaInfoDialog(
                    context,
                    strings: t,
                    item: item,
                    displayTitle: title,
                  );
                } else if (act == 'folder') {
                  final updated = await showAssignMediaFoldersDialog(
                    context,
                    strings: t,
                    itemKey: item.stableKey,
                    initialFolderIds: meta.folderIds,
                  );
                  if (updated != null && mounted) {
                    await _reloadMetaAndFolders();
                  }
                } else if (act == 'export_wb_pdf') {
                  SavedWhiteboardNote? note;
                  for (final n in _wbNotes) {
                    if (n.id == item.whiteboardNoteId) {
                      note = n;
                      break;
                    }
                  }
                  if (note != null) {
                    final ok = await StudioPdfExport.exportWhiteboardNote(note);
                    if (mounted) {
                      showTopForegroundNotice(
                        context,
                        message: ok
                            ? t.anyFileExportedToDownloads
                            : t.anyFileSaveFailed,
                        textDirection: t.textDirection,
                        icon: ok
                            ? Icons.download_done_rounded
                            : Icons.error_outline_rounded,
                      );
                    }
                  }
                } else if (act == 'rename') {
                  await _renameFileItem(t, item, title);
                } else if (act == 'delete_wb') {
                  if (item.whiteboardNoteId != null) {
                    final ok = await confirmDiscardUnsavedChanges(
                      context,
                      strings: t,
                    );
                    if (ok) {
                      await WhiteboardStorageService.deleteNote(
                        item.whiteboardNoteId!,
                      );
                      await _reloadMetaAndFolders();
                    }
                  }
                } else if (act == 'trash') {
                  await _moveItemToTrash(t, item);
                } else if (act == 'print') {
                  if (item.isPdf) {
                    await showPdfPrintFlow(
                      context,
                      strings: t,
                      item: item,
                      displayTitle: title,
                    );
                  }
                } else if (act == 'lock_pdf') {
                  if (item.isPdf) {
                    final ok = await showPdfLockFlow(
                      context,
                      strings: t,
                      item: item,
                      displayTitle: title,
                    );
                    if (ok && mounted) {
                      await _scanStorage();
                    }
                  }
                } else if (act == 'remove_pdf_password') {
                  if (item.isPdf) {
                    final ok = await showPdfRemovePasswordFlow(
                      context,
                      strings: t,
                      item: item,
                      displayTitle: title,
                    );
                    if (ok && mounted) {
                      await _scanStorage();
                    }
                  }
                } else if (act == 'share') {
                  if (item.isPdf) {
                    await showPdfShareOptionsSheet(
                      context,
                      strings: t,
                      item: item,
                      displayTitle: title,
                    );
                  } else {
                    await shareMediaItem(item, displayTitle: title);
                  }
                } else if (act == 'external') {
                  final ok = await MediaLibraryBridge.instance.openExternalApp(
                    filePath: item.path,
                    contentUri: item.contentUri,
                    mimeType: item.mimeType,
                  );
                  if (!ok && mounted) {
                    showTopForegroundNotice(
                      context,
                      message: t.anyFileNoExternalApp,
                      textDirection: t.textDirection,
                      icon: Icons.error_outline_rounded,
                    );
                  }
                }
              },
              itemBuilder: (_) => [
                if (item.isWhiteboard)
                  PopupMenuItem(
                    value: 'open_wb',
                    child: Text(t.anyFileOpenWhiteboard),
                  ),
                PopupMenuItem(
                  value: 'info',
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 18),
                      const SizedBox(width: 8),
                      Text(t.anyFileInfoTitle),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'folder',
                  child: Row(
                    children: [
                      const Icon(Icons.folder_outlined, size: 18),
                      const SizedBox(width: 8),
                      Text(t.anyFileAddToFolders),
                    ],
                  ),
                ),
                if (item.isWhiteboard)
                  PopupMenuItem(
                    value: 'export_wb_pdf',
                    child: Text(t.anyFileExportPdf),
                  ),
                PopupMenuItem(
                  value: 'rename',
                  child: Row(
                    children: [
                      const Icon(Icons.edit_rounded, size: 18),
                      const SizedBox(width: 8),
                      Text(t.mediaRenameFile),
                    ],
                  ),
                ),
                if (item.isPdf)
                  PopupMenuItem(
                    value: 'print',
                    child: Row(
                      children: [
                        const Icon(Icons.print_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text(t.pdfPrintLabel),
                      ],
                    ),
                  ),
                if (item.isPdf &&
                    MediaLibraryBridge.instance.isPdfSecuritySupported) ...[
                  PopupMenuItem(
                    value: 'lock_pdf',
                    child: Row(
                      children: [
                        const Icon(Icons.lock_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text(t.pdfLockMenuLabel),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'remove_pdf_password',
                    child: Row(
                      children: [
                        const Icon(Icons.lock_open_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text(t.pdfRemovePasswordMenuLabel),
                      ],
                    ),
                  ),
                ],
                if (!item.isWhiteboard)
                  PopupMenuItem(
                    value: 'share',
                    child: Row(
                      children: [
                        const Icon(Icons.share_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text(t.share),
                      ],
                    ),
                  ),
                if (!item.isWhiteboard && !kIsWeb)
                  PopupMenuItem(
                    value: 'external',
                    child: Row(
                      children: [
                        const Icon(Icons.open_in_new_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text(t.anyFileOpenExternal),
                      ],
                    ),
                  ),
                if (!item.isWhiteboard && !kIsWeb)
                  PopupMenuItem(
                    value: 'trash',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          t.anyFileMoveToTrash,
                          style: const TextStyle(color: Color(0xFFDC2626)),
                        ),
                      ],
                    ),
                  ),
                if (item.isWhiteboard)
                  PopupMenuItem(
                    value: 'delete_wb',
                    child: Text(
                      t.whiteboardDeleteLabel,
                      style: const TextStyle(color: Color(0xFFDC2626)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  const _HeroTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: accent.withValues(alpha: isDark ? 0.2 : 0.11),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: accent.withValues(alpha: 0.32)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: accent, size: 20),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormatTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String countText;
  final Color accent;
  final VoidCallback onTap;

  const _FormatTile({
    required this.icon,
    required this.title,
    required this.countText,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? const Color(0xFF171E1B) : Colors.white,
      borderRadius: BorderRadius.circular(13),
      elevation: isDark ? 0 : 0.8,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: accent.withValues(alpha: isDark ? 0.34 : 0.2),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accent, size: 19),
              ),
              const SizedBox(height: 7),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w800,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                countText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.2,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionBanner extends StatelessWidget {
  final AppStrings strings;
  final VoidCallback onGrant;

  const _PermissionBanner({
    required this.strings,
    required this.onGrant,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFF59E0B)),
        ),
        child: Row(
          children: [
            const Icon(Icons.folder_special_rounded, color: Color(0xFFB45309)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                strings.anyFileAllFilesPermissionDesc,
                style: TextStyle(fontSize: 11.5, color: cs.onSurface),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB45309),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: onGrant,
              child: Text(strings.mediaGrantAccess),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lightweight pinch-to-zoom image preview shown inside the compact **Ibadia**
/// app. Tapping **Edit in AnyFile** opens the standalone **AnyFile** studio app
/// (or its web PWA fallback).
class _LightImagePreviewScreen extends StatefulWidget {
  final MediaLibraryItem item;
  final Uint8List? initialThumbnail;

  const _LightImagePreviewScreen({
    required this.item,
    this.initialThumbnail,
  });

  @override
  State<_LightImagePreviewScreen> createState() =>
      _LightImagePreviewScreenState();
}

class _LightImagePreviewScreenState extends State<_LightImagePreviewScreen> {
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _bytes = widget.item.webBytes != null && widget.item.webBytes!.isNotEmpty
        ? Uint8List.fromList(widget.item.webBytes!)
        : widget.initialThumbnail;
    _loadFullBytes();
  }

  Future<void> _loadFullBytes() async {
    if (widget.item.webBytes != null && widget.item.webBytes!.isNotEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final loaded = await MediaLibraryBridge.instance.readFileBytes(
      filePath: widget.item.path.isNotEmpty ? widget.item.path : null,
      contentUri:
          widget.item.contentUri.isNotEmpty ? widget.item.contentUri : null,
    );
    if (!mounted) return;
    setState(() {
      if (loaded != null && loaded.isNotEmpty) {
        _bytes = loaded;
      }
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dir = Directionality.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: AppBranding.headerEmerald,
        foregroundColor: Colors.white,
        title: Text(
          widget.item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => launchFullAnyFileStudio(
              context,
              textDirection: dir,
              featureLabel: 'Image Editor',
            ),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: const Icon(Icons.edit_rounded, size: 17),
            label: const Text('AnyFile'),
          ),
        ],
      ),
      body: Center(
        child: _bytes != null && _bytes!.isNotEmpty
            ? InteractiveViewer(
                minScale: 0.5,
                maxScale: 6.0,
                child: Image.memory(
                  _bytes!,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              )
            : _loading
                ? const CircularProgressIndicator(color: Colors.white)
                : const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white54,
                    size: 56,
                  ),
      ),
    );
  }
}
