import 'dart:convert';

import 'hive_db.dart';
import 'media_library_models.dart';
import 'shared_suite_sync_service.dart';

/// Persists virtual folders, stars, custom display names, resume positions,
/// and normalized per-page PDF pen annotations in Hive.
class MediaLibraryService {
  MediaLibraryService._();
  static final MediaLibraryService instance = MediaLibraryService._();

  static const String _foldersKey = 'media_folders_v1';
  static const String _metaKey = 'media_item_meta_v1';
  static const String _annotationsKey = 'pdf_annotations_v1';
  static const String _indexCacheKey = 'media_index_cache_v1';
  static const String _indexSyncMsKey = 'media_index_sync_ms_v1';
  static const String _trashKey = 'media_trash_v1';
  static const String _pdfCustomColorsKey = 'pdf_custom_colors_v1';
  static const String _pdfInkDraftsKey = 'pdf_ink_drafts_v1';
  static const String _pdfMasksKey = 'pdf_masks_v1';
  static const String _gridPrefsKey = 'anyfile_grid_mode_v1';
  static const String _videoHoldSpeedKey = 'anyfile_video_hold_speed_v1';

  // Web session memory cache for manually imported PDFs & Videos.
  final List<MediaLibraryItem> _importedItems = [];
  List<MediaLibraryItem> get importedItems => List.unmodifiable(_importedItems);

  void rememberImportedItem(MediaLibraryItem item) {
    _importedItems.removeWhere((e) => e.stableKey == item.stableKey);
    _importedItems.insert(0, item);
  }

  // ----- Folders -----

  Future<List<MediaFolder>> _loadLocalFolders() async {
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_foldersKey);
      if (raw is! String || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final list = decoded
          .whereType<Map>()
          .map((e) => MediaFolder.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<List<MediaFolder>> loadFolders() async {
    final local = await _loadLocalFolders();
    if (!SharedSuiteSyncService.instance.isSupported) return local;
    try {
      final merged = await SharedSuiteSyncService.instance.syncListStore(
        storeName: SharedSuiteSyncService.storeAnyFileFolders,
        localItems: local.map((f) => f.toJson()).toList(),
      );
      final list = merged
          .map((e) => MediaFolder.fromJson(e))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      await _saveFoldersLocalOnly(list);
      return list;
    } catch (_) {
      return local;
    }
  }

  Future<void> _saveFoldersLocalOnly(List<MediaFolder> folders) async {
    await HiveDb.instance.ensureInitialized();
    await HiveDb.instance.appPrefsBox.put(
      _foldersKey,
      jsonEncode(folders.map((f) => f.toJson()).toList()),
    );
    await HiveDb.instance.appPrefsBox.flush();
  }

  Future<void> _saveFolders(
    List<MediaFolder> folders, {
    Set<String> deletedIds = const <String>{},
  }) async {
    await _saveFoldersLocalOnly(folders);
    await SharedSuiteSyncService.instance.writeListStore(
      storeName: SharedSuiteSyncService.storeAnyFileFolders,
      items: folders.map((f) => f.toJson()).toList(),
      deletedIds: deletedIds,
    );
  }

  List<MediaFolder> childrenOf(List<MediaFolder> all, String? parentId) {
    final kids = all
        .where((f) => (f.parentId ?? '') == (parentId ?? ''))
        .toList();
    kids.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return kids;
  }

  List<MediaFolder> breadcrumbsFor(List<MediaFolder> all, String? folderId) {
    if (folderId == null || folderId.isEmpty) return const [];
    final byId = {for (final f in all) f.id: f};
    final chain = <MediaFolder>[];
    final seen = <String>{};
    String? cur = folderId;
    while (cur != null && cur.isNotEmpty && seen.add(cur)) {
      final f = byId[cur];
      if (f == null) break;
      chain.insert(0, f);
      cur = f.parentId;
    }
    return chain;
  }

  Set<String> descendantIds(List<MediaFolder> all, String rootId) {
    final result = <String>{rootId};
    bool added = true;
    while (added) {
      added = false;
      for (final f in all) {
        if (f.parentId != null &&
            result.contains(f.parentId) &&
            result.add(f.id)) {
          added = true;
        }
      }
    }
    return result;
  }

  Future<List<MediaFolder>> createFolder(
    String name, {
    String? parentId,
  }) async {
    final clean = name.trim();
    final folders = List<MediaFolder>.from(await loadFolders());
    if (clean.isEmpty) return folders;
    final now = DateTime.now().millisecondsSinceEpoch;
    folders.add(
      MediaFolder(
        id: 'fld_${now}_${folders.length + 1}',
        name: clean,
        parentId: (parentId != null && parentId.isNotEmpty) ? parentId : null,
        createdAtMs: now,
        updatedAtMs: now,
      ),
    );
    folders.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    await _saveFolders(folders);
    return folders;
  }

  Future<List<MediaFolder>> renameFolder(String folderId, String newName) async {
    final clean = newName.trim();
    final folders = List<MediaFolder>.from(await loadFolders());
    if (clean.isEmpty) return folders;
    final idx = folders.indexWhere((f) => f.id == folderId);
    if (idx >= 0) {
      folders[idx] = folders[idx].copyWith(
        name: clean,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      folders.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      await _saveFolders(folders);
    }
    return folders;
  }

  /// Moves a folder under [newParentId] (or top level if null), preventing cycles.
  Future<List<MediaFolder>> moveFolder(
    String folderId,
    String? newParentId,
  ) async {
    final folders = List<MediaFolder>.from(await loadFolders());
    final blocked = descendantIds(folders, folderId);
    if (newParentId != null && blocked.contains(newParentId)) {
      return folders;
    }
    final idx = folders.indexWhere((f) => f.id == folderId);
    if (idx >= 0) {
      folders[idx] = (newParentId == null || newParentId.isEmpty)
          ? folders[idx].copyWith(
              clearParent: true,
              updatedAtMs: DateTime.now().millisecondsSinceEpoch,
            )
          : folders[idx].copyWith(
              parentId: newParentId,
              updatedAtMs: DateTime.now().millisecondsSinceEpoch,
            );
      await _saveFolders(folders);
    }
    return folders;
  }

  /// Removes the virtual folder and its nested virtual subfolders from Ibadia
  /// (never deletes actual device files).
  Future<List<MediaFolder>> deleteFolder(String folderId) async {
    final folders = List<MediaFolder>.from(await loadFolders());
    final toRemove = descendantIds(folders, folderId);
    folders.removeWhere((f) => toRemove.contains(f.id));
    await _saveFolders(folders, deletedIds: toRemove);

    final metaMap = Map<String, MediaItemMeta>.from(await loadAllMeta());
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final touched = <String, MediaItemMeta>{};
    for (final entry in metaMap.entries.toList()) {
      final hasAny = entry.value.folderIds.any(toRemove.contains);
      if (hasAny) {
        final next = entry.value.copyWith(
          folderIds: entry.value.folderIds
              .where((id) => !toRemove.contains(id))
              .toList(),
          updatedAtMs: nowMs,
        );
        metaMap[entry.key] = next;
        touched[entry.key] = next;
      }
    }
    if (touched.isNotEmpty) {
      await _saveAllMetaLocalOnly(metaMap);
      for (final e in touched.entries) {
        await SharedSuiteSyncService.instance.upsertMapEntry(
          storeName: SharedSuiteSyncService.storeAnyFileMeta,
          key: e.key,
          value: e.value.toJson(),
          remove: false,
          updatedAtMs: nowMs,
        );
      }
    }
    return folders;
  }

  // ----- Item Metadata (Custom Name, Star, Folders, Resume Position) -----

  Future<Map<String, MediaItemMeta>> _loadLocalMeta() async {
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_metaKey);
      if (raw is! String || raw.isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final out = <String, MediaItemMeta>{};
      decoded.forEach((k, v) {
        if (k is String && v is Map) {
          out[k] = MediaItemMeta.fromJson(Map<String, dynamic>.from(v));
        }
      });
      return out;
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, MediaItemMeta>> loadAllMeta() async {
    final local = await _loadLocalMeta();
    if (!SharedSuiteSyncService.instance.isSupported) return local;
    try {
      final localJson = <String, dynamic>{};
      final localTs = <String, int>{};
      local.forEach((k, v) {
        localJson[k] = v.toJson();
        localTs[k] = v.updatedAtMs;
      });
      final mergedRaw = await SharedSuiteSyncService.instance.syncMapStore(
        storeName: SharedSuiteSyncService.storeAnyFileMeta,
        localMap: localJson,
        localTimestamps: localTs,
      );
      final out = <String, MediaItemMeta>{};
      mergedRaw.forEach((k, v) {
        if (v is Map) {
          out[k] = MediaItemMeta.fromJson(Map<String, dynamic>.from(v));
        }
      });
      await _saveAllMetaLocalOnly(out);
      return out;
    } catch (_) {
      return local;
    }
  }

  Future<void> _saveAllMetaLocalOnly(Map<String, MediaItemMeta> map) async {
    await HiveDb.instance.ensureInitialized();
    final encoded = <String, dynamic>{};
    map.forEach((k, v) => encoded[k] = v.toJson());
    await HiveDb.instance.appPrefsBox.put(_metaKey, jsonEncode(encoded));
    await HiveDb.instance.appPrefsBox.flush();
  }

  Future<MediaItemMeta> getMeta(String itemKey) async {
    final all = await loadAllMeta();
    return all[itemKey] ?? const MediaItemMeta();
  }

  Future<MediaItemMeta> updateMeta(
    String itemKey,
    MediaItemMeta Function(MediaItemMeta current) transform,
  ) async {
    final all = Map<String, MediaItemMeta>.from(await loadAllMeta());
    final current = all[itemKey] ?? const MediaItemMeta();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final next = transform(current).copyWith(updatedAtMs: nowMs);
    all[itemKey] = next;
    await _saveAllMetaLocalOnly(all);
    await SharedSuiteSyncService.instance.upsertMapEntry(
      storeName: SharedSuiteSyncService.storeAnyFileMeta,
      key: itemKey,
      value: next.toJson(),
      remove: false,
      updatedAtMs: nowMs,
    );
    return next;
  }

  Future<MediaItemMeta> toggleStar(String itemKey) {
    return updateMeta(
      itemKey,
      (m) => m.copyWith(isStarred: !m.isStarred),
    );
  }

  Future<MediaItemMeta> setCustomTitle(String itemKey, String title) {
    final clean = title.trim();
    return updateMeta(
      itemKey,
      (m) => clean.isEmpty
          ? m.copyWith(clearCustomTitle: true)
          : m.copyWith(customTitle: clean),
    );
  }

  Future<MediaItemMeta> setItemFolders(
    String itemKey,
    List<String> folderIds,
  ) {
    return updateMeta(
      itemKey,
      (m) => m.copyWith(folderIds: folderIds.toSet().toList()),
    );
  }

  Future<void> saveLastPdfPage(String itemKey, int pageIndex) async {
    await updateMeta(
      itemKey,
      (m) => m.copyWith(lastPdfPage: pageIndex < 0 ? 0 : pageIndex),
    );
  }

  Future<void> saveLastPdfScroll(
    String itemKey,
    int pageIndex,
    double scrollOffset,
  ) async {
    await updateMeta(
      itemKey,
      (m) => m.copyWith(
        lastPdfPage: pageIndex < 0 ? 0 : pageIndex,
        lastPdfScrollOffset: scrollOffset < 0 ? 0.0 : scrollOffset,
      ),
    );
  }

  Future<void> saveLastVideoPosition(String itemKey, int positionMs) async {
    await updateMeta(
      itemKey,
      (m) => m.copyWith(lastVideoPositionMs: positionMs < 0 ? 0 : positionMs),
    );
  }

  Future<void> saveLastAudioPosition(String itemKey, int positionMs) async {
    await updateMeta(
      itemKey,
      (m) => m.copyWith(lastAudioPositionMs: positionMs < 0 ? 0 : positionMs),
    );
  }

  // ----- Per-Page PDF Pen Annotations -----

  String _pageKey(String itemKey, int pageIndex) => '$itemKey::p$pageIndex';

  Future<Map<String, List<PdfPageStroke>>> _loadAllAnnotations() async {
    final local = <String, List<PdfPageStroke>>{};
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_annotationsKey);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (k is String && v is List) {
              local[k] = v
                  .whereType<Map>()
                  .map(
                    (e) =>
                        PdfPageStroke.fromJson(Map<String, dynamic>.from(e)),
                  )
                  .toList();
            }
          });
        }
      }
    } catch (_) {}

    if (!SharedSuiteSyncService.instance.isSupported) return local;
    try {
      final localJson = <String, dynamic>{};
      local.forEach((k, v) {
        localJson[k] = v.map((s) => s.toJson()).toList();
      });
      final mergedRaw = await SharedSuiteSyncService.instance.syncMapStore(
        storeName: SharedSuiteSyncService.storePdfAnnotations,
        localMap: localJson,
      );
      final out = <String, List<PdfPageStroke>>{};
      mergedRaw.forEach((k, v) {
        if (v is List) {
          out[k] = v
              .whereType<Map>()
              .map((e) => PdfPageStroke.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      });
      await _saveAllAnnotationsLocalOnly(out);
      return out;
    } catch (_) {
      return local;
    }
  }

  Future<void> _saveAllAnnotationsLocalOnly(
    Map<String, List<PdfPageStroke>> all,
  ) async {
    await HiveDb.instance.ensureInitialized();
    final encoded = <String, dynamic>{};
    all.forEach((k, v) {
      encoded[k] = v.map((s) => s.toJson()).toList();
    });
    await HiveDb.instance.appPrefsBox.put(_annotationsKey, jsonEncode(encoded));
    await HiveDb.instance.appPrefsBox.flush();
  }

  Future<List<PdfPageStroke>> loadPageStrokes(
    String itemKey,
    int pageIndex,
  ) async {
    final all = await _loadAllAnnotations();
    return all[_pageKey(itemKey, pageIndex)] ?? const [];
  }

  Future<Map<int, List<PdfPageStroke>>> loadDocumentStrokes(
    String itemKey,
  ) async {
    final all = await _loadAllAnnotations();
    final prefix = '$itemKey::p';
    final out = <int, List<PdfPageStroke>>{};
    all.forEach((k, v) {
      if (k.startsWith(prefix) && v.isNotEmpty) {
        final idx = int.tryParse(k.substring(prefix.length));
        if (idx != null) out[idx] = v;
      }
    });
    return out;
  }

  Future<void> savePageStrokes(
    String itemKey,
    int pageIndex,
    List<PdfPageStroke> strokes,
  ) async {
    final all = await _loadAllAnnotations();
    final key = _pageKey(itemKey, pageIndex);
    if (strokes.isEmpty) {
      all.remove(key);
    } else {
      all[key] = strokes;
    }
    await _saveAllAnnotationsLocalOnly(all);
    await SharedSuiteSyncService.instance.upsertMapEntry(
      storeName: SharedSuiteSyncService.storePdfAnnotations,
      key: key,
      value: strokes.isEmpty ? null : strokes.map((s) => s.toJson()).toList(),
      remove: strokes.isEmpty,
    );
  }

  /// Atomically migrates metadata and saved PDF strokes when a file is renamed on disk.
  Future<void> migrateItemKey(String oldKey, String newKey) async {
    if (oldKey.isEmpty || newKey.isEmpty || oldKey == newKey) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final allMeta = Map<String, MediaItemMeta>.from(await loadAllMeta());
    final existing = allMeta.remove(oldKey);
    if (existing != null) {
      final moved = existing.copyWith(
        clearCustomTitle: true,
        updatedAtMs: nowMs,
      );
      allMeta[newKey] = moved;
      await _saveAllMetaLocalOnly(allMeta);
      await SharedSuiteSyncService.instance.upsertMapEntry(
        storeName: SharedSuiteSyncService.storeAnyFileMeta,
        key: oldKey,
        remove: true,
        updatedAtMs: nowMs,
      );
      await SharedSuiteSyncService.instance.upsertMapEntry(
        storeName: SharedSuiteSyncService.storeAnyFileMeta,
        key: newKey,
        value: moved.toJson(),
        remove: false,
        updatedAtMs: nowMs,
      );
    }

    final allInk = await _loadAllAnnotations();
    final oldPrefix = '$oldKey::p';
    final removedInkKeys = <String>[];
    final moves = <String, List<PdfPageStroke>>{};
    for (final entry in allInk.entries.toList()) {
      if (entry.key.startsWith(oldPrefix)) {
        final pagePart = entry.key.substring(oldPrefix.length);
        moves['$newKey::p$pagePart'] = entry.value;
        removedInkKeys.add(entry.key);
        allInk.remove(entry.key);
      }
    }
    if (moves.isNotEmpty) {
      allInk.addAll(moves);
      await _saveAllAnnotationsLocalOnly(allInk);
      for (final rk in removedInkKeys) {
        await SharedSuiteSyncService.instance.upsertMapEntry(
          storeName: SharedSuiteSyncService.storePdfAnnotations,
          key: rk,
          remove: true,
          updatedAtMs: nowMs,
        );
      }
      for (final e in moves.entries) {
        await SharedSuiteSyncService.instance.upsertMapEntry(
          storeName: SharedSuiteSyncService.storePdfAnnotations,
          key: e.key,
          value: e.value.map((s) => s.toJson()).toList(),
          remove: false,
          updatedAtMs: nowMs,
        );
      }
    }

    final allMasks = await _loadAllMasksMap();
    final movedMasks = allMasks.remove(oldKey);
    if (movedMasks != null) {
      allMasks[newKey] = movedMasks;
      await _saveAllMasksMapLocalOnly(allMasks);
      await SharedSuiteSyncService.instance.upsertMapEntry(
        storeName: SharedSuiteSyncService.storePdfMasks,
        key: oldKey,
        remove: true,
        updatedAtMs: nowMs,
      );
      await SharedSuiteSyncService.instance.upsertMapEntry(
        storeName: SharedSuiteSyncService.storePdfMasks,
        key: newKey,
        value: movedMasks,
        remove: false,
        updatedAtMs: nowMs,
      );
    }
  }

  Future<void> removeItemData(String itemKey) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final allMeta = Map<String, MediaItemMeta>.from(await loadAllMeta());
    if (allMeta.remove(itemKey) != null) {
      await _saveAllMetaLocalOnly(allMeta);
      await SharedSuiteSyncService.instance.upsertMapEntry(
        storeName: SharedSuiteSyncService.storeAnyFileMeta,
        key: itemKey,
        remove: true,
        updatedAtMs: nowMs,
      );
    }
    final allInk = await _loadAllAnnotations();
    final prefix = '$itemKey::p';
    final removedInk =
        allInk.keys.where((k) => k.startsWith(prefix)).toList();
    if (removedInk.isNotEmpty) {
      for (final rk in removedInk) {
        allInk.remove(rk);
      }
      await _saveAllAnnotationsLocalOnly(allInk);
      for (final rk in removedInk) {
        await SharedSuiteSyncService.instance.upsertMapEntry(
          storeName: SharedSuiteSyncService.storePdfAnnotations,
          key: rk,
          remove: true,
          updatedAtMs: nowMs,
        );
      }
    }
    final allMasks = await _loadAllMasksMap();
    if (allMasks.remove(itemKey) != null) {
      await _saveAllMasksMapLocalOnly(allMasks);
      await SharedSuiteSyncService.instance.upsertMapEntry(
        storeName: SharedSuiteSyncService.storePdfMasks,
        key: itemKey,
        remove: true,
        updatedAtMs: nowMs,
      );
    }
    await clearInkDraft(itemKey);
  }

  // ----- Instant Cached Media Index -----

  Future<List<MediaLibraryItem>> loadCachedIndex() async {
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_indexCacheKey);
      if (raw is! String || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => MediaLibraryItem.fromCacheJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveCachedIndex(List<MediaLibraryItem> items) async {
    try {
      await HiveDb.instance.ensureInitialized();
      final nonWb = items.where((e) => !e.isWhiteboard).toList();
      await HiveDb.instance.appPrefsBox.put(
        _indexCacheKey,
        jsonEncode(nonWb.map((e) => e.toCacheJson()).toList()),
      );
      await HiveDb.instance.appPrefsBox.put(
        _indexSyncMsKey,
        DateTime.now().millisecondsSinceEpoch,
      );
      await HiveDb.instance.appPrefsBox.flush();
    } catch (_) {}
  }

  Future<int> getLastIndexSyncMs() async {
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_indexSyncMsKey);
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
    } catch (_) {}
    return 0;
  }

  // ----- Trash Registry -----

  Future<List<TrashMediaItem>> _loadLocalTrash() async {
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_trashKey);
      if (raw is! String || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final list = decoded
          .whereType<Map>()
          .map((e) => TrashMediaItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      list.sort((a, b) => b.deletedAtMs.compareTo(a.deletedAtMs));
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<List<TrashMediaItem>> loadTrash() async {
    final local = await _loadLocalTrash();
    if (!SharedSuiteSyncService.instance.isSupported) return local;
    try {
      final merged = await SharedSuiteSyncService.instance.syncListStore(
        storeName: SharedSuiteSyncService.storeAnyFileTrash,
        localItems: local.map((e) => e.toJson()).toList(),
        timestampKey: 'deletedAtMs',
      );
      final list = merged
          .map((e) => TrashMediaItem.fromJson(e))
          .toList()
        ..sort((a, b) => b.deletedAtMs.compareTo(a.deletedAtMs));
      await _saveTrashLocalOnly(list);
      return list;
    } catch (_) {
      return local;
    }
  }

  Future<void> _saveTrashLocalOnly(List<TrashMediaItem> items) async {
    await HiveDb.instance.ensureInitialized();
    await HiveDb.instance.appPrefsBox.put(
      _trashKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
    await HiveDb.instance.appPrefsBox.flush();
  }

  Future<void> saveTrash(
    List<TrashMediaItem> items, {
    Set<String> deletedIds = const <String>{},
  }) async {
    await _saveTrashLocalOnly(items);
    await SharedSuiteSyncService.instance.writeListStore(
      storeName: SharedSuiteSyncService.storeAnyFileTrash,
      items: items.map((e) => e.toJson()).toList(),
      deletedIds: deletedIds,
    );
  }

  Future<List<TrashMediaItem>> addTrashItem(TrashMediaItem item) async {
    final list = List<TrashMediaItem>.from(await loadTrash());
    list.removeWhere((e) => e.id == item.id || e.trashPath == item.trashPath);
    list.insert(0, item);
    await saveTrash(list);
    return list;
  }

  Future<List<TrashMediaItem>> removeTrashItem(String id) async {
    final list = List<TrashMediaItem>.from(await loadTrash());
    list.removeWhere((e) => e.id == id);
    await saveTrash(list, deletedIds: {id});
    return list;
  }

  // ----- Saved Custom PDF Annotation Colors -----

  Future<List<int>> loadPdfCustomColors() async {
    List<int> local = const [];
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_pdfCustomColorsKey);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          local = decoded.whereType<num>().map((e) => e.toInt()).toList();
        }
      }
    } catch (_) {}

    if (!SharedSuiteSyncService.instance.isSupported) return local;
    try {
      final shared = await SharedSuiteSyncService.instance.readValueStore(
        SharedSuiteSyncService.storePdfCustomColors,
      );
      if (shared is List) {
        final colors = shared.whereType<num>().map((e) => e.toInt()).toList();
        await HiveDb.instance.ensureInitialized();
        await HiveDb.instance.appPrefsBox.put(
          _pdfCustomColorsKey,
          jsonEncode(colors),
        );
        await HiveDb.instance.appPrefsBox.flush();
        return colors;
      } else if (local.isNotEmpty) {
        await SharedSuiteSyncService.instance.writeValueStore(
          SharedSuiteSyncService.storePdfCustomColors,
          local,
        );
      }
    } catch (_) {}
    return local;
  }

  Future<void> savePdfCustomColors(List<int> colors) async {
    await HiveDb.instance.ensureInitialized();
    await HiveDb.instance.appPrefsBox.put(
      _pdfCustomColorsKey,
      jsonEncode(colors),
    );
    await HiveDb.instance.appPrefsBox.flush();
    await SharedSuiteSyncService.instance.writeValueStore(
      SharedSuiteSyncService.storePdfCustomColors,
      colors,
    );
  }

  // ----- Auto-Saved Unsaved Ink Draft Recovery -----

  Future<Map<String, dynamic>> _loadDraftMap() async {
    Map<String, dynamic> local = {};
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_pdfInkDraftsKey);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) local = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}

    if (!SharedSuiteSyncService.instance.isSupported) return local;
    try {
      final merged = await SharedSuiteSyncService.instance.syncMapStore(
        storeName: SharedSuiteSyncService.storePdfInkDrafts,
        localMap: local,
      );
      await HiveDb.instance.ensureInitialized();
      await HiveDb.instance.appPrefsBox.put(
        _pdfInkDraftsKey,
        jsonEncode(merged),
      );
      return merged;
    } catch (_) {
      return local;
    }
  }

  Future<void> saveInkDraft(
    String itemKey,
    Map<int, List<PdfPageStroke>> strokesByPage,
  ) async {
    final map = await _loadDraftMap();
    final docObj = <String, dynamic>{};
    strokesByPage.forEach((p, list) {
      if (list.isNotEmpty) {
        docObj[p.toString()] = list.map((s) => s.toJson()).toList();
      }
    });
    if (docObj.isEmpty) {
      map.remove(itemKey);
    } else {
      map[itemKey] = docObj;
    }
    await HiveDb.instance.ensureInitialized();
    await HiveDb.instance.appPrefsBox.put(_pdfInkDraftsKey, jsonEncode(map));
    await SharedSuiteSyncService.instance.upsertMapEntry(
      storeName: SharedSuiteSyncService.storePdfInkDrafts,
      key: itemKey,
      value: docObj.isEmpty ? null : docObj,
      remove: docObj.isEmpty,
    );
  }

  Future<Map<int, List<PdfPageStroke>>?> loadInkDraft(String itemKey) async {
    final map = await _loadDraftMap();
    final raw = map[itemKey];
    if (raw is! Map) return null;
    final out = <int, List<PdfPageStroke>>{};
    raw.forEach((k, v) {
      final pIdx = int.tryParse(k.toString());
      if (pIdx != null && v is List) {
        final list = v
            .whereType<Map>()
            .map((e) => PdfPageStroke.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (list.isNotEmpty) out[pIdx] = list;
      }
    });
    return out.isEmpty ? null : out;
  }

  Future<void> clearInkDraft(String itemKey) async {
    final map = await _loadDraftMap();
    if (map.remove(itemKey) != null) {
      await HiveDb.instance.ensureInitialized();
      await HiveDb.instance.appPrefsBox.put(_pdfInkDraftsKey, jsonEncode(map));
      await SharedSuiteSyncService.instance.upsertMapEntry(
        storeName: SharedSuiteSyncService.storePdfInkDrafts,
        key: itemKey,
        remove: true,
      );
    }
  }

  // ----- Interactive PDF Valuation Masks (Per-Document, Per-Page) -----

  Future<Map<String, dynamic>> _loadAllMasksMap() async {
    Map<String, dynamic> local = {};
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_pdfMasksKey);
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) local = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}

    if (!SharedSuiteSyncService.instance.isSupported) return local;
    try {
      final merged = await SharedSuiteSyncService.instance.syncMapStore(
        storeName: SharedSuiteSyncService.storePdfMasks,
        localMap: local,
      );
      await _saveAllMasksMapLocalOnly(merged);
      return merged;
    } catch (_) {
      return local;
    }
  }

  Future<void> _saveAllMasksMapLocalOnly(Map<String, dynamic> map) async {
    await HiveDb.instance.ensureInitialized();
    await HiveDb.instance.appPrefsBox.put(_pdfMasksKey, jsonEncode(map));
    await HiveDb.instance.appPrefsBox.flush();
  }

  Future<Map<int, List<PdfMaskItem>>> loadDocumentMasks(String itemKey) async {
    final map = await _loadAllMasksMap();
    final raw = map[itemKey];
    if (raw is! Map) return {};
    final out = <int, List<PdfMaskItem>>{};
    raw.forEach((k, v) {
      final pIdx = int.tryParse(k.toString());
      if (pIdx != null && v is List) {
        final list = v
            .whereType<Map>()
            .map((e) => PdfMaskItem.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (list.isNotEmpty) out[pIdx] = list;
      }
    });
    return out;
  }

  Future<void> saveDocumentMasks(
    String itemKey,
    Map<int, List<PdfMaskItem>> masksByPage,
  ) async {
    final map = await _loadAllMasksMap();
    final docObj = <String, dynamic>{};
    masksByPage.forEach((p, list) {
      if (list.isNotEmpty) {
        docObj[p.toString()] = list.map((m) => m.toJson()).toList();
      }
    });
    if (docObj.isEmpty) {
      map.remove(itemKey);
    } else {
      map[itemKey] = docObj;
    }
    await _saveAllMasksMapLocalOnly(map);
    await SharedSuiteSyncService.instance.upsertMapEntry(
      storeName: SharedSuiteSyncService.storePdfMasks,
      key: itemKey,
      value: docObj.isEmpty ? null : docObj,
      remove: docObj.isEmpty,
    );
  }

  // ----- Per-Category AnyFile Grid/List View Preferences -----

  Future<Map<MediaKind, bool>> loadGridModePrefs() async {
    final defaults = <MediaKind, bool>{
      MediaKind.video: true,
      MediaKind.image: true,
      MediaKind.pdf: false,
      MediaKind.excel: false,
      MediaKind.word: false,
      MediaKind.ppt: false,
      MediaKind.whiteboard: false,
      MediaKind.audio: false,
    };
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_gridPrefsKey);
      if (raw is! String || raw.isEmpty) return defaults;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return defaults;
      for (final kind in MediaKind.values) {
        final v = decoded[kind.name];
        if (v is bool) {
          defaults[kind] = v;
        }
      }
    } catch (_) {}
    return defaults;
  }

  Future<void> saveGridModePref(MediaKind kind, bool isGrid) async {
    try {
      final prefs = await loadGridModePrefs();
      prefs[kind] = isGrid;
      final map = <String, bool>{};
      prefs.forEach((k, v) => map[k.name] = v);
      await HiveDb.instance.ensureInitialized();
      await HiveDb.instance.appPrefsBox.put(_gridPrefsKey, jsonEncode(map));
      await HiveDb.instance.appPrefsBox.flush();
    } catch (_) {}
  }

  // ----- Video Player Remembered Press-and-Hold Speed (0.10x - 4.0x) -----

  Future<double> loadVideoHoldSpeed() async {
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_videoHoldSpeedKey);
      if (raw is num) {
        return raw.toDouble().clamp(0.10, 4.0);
      }
      if (raw is String) {
        final parsed = double.tryParse(raw);
        if (parsed != null) return parsed.clamp(0.10, 4.0);
      }
    } catch (_) {}
    return 2.0;
  }

  Future<void> saveVideoHoldSpeed(double speed) async {
    try {
      final safe = speed.clamp(0.10, 4.0);
      await HiveDb.instance.ensureInitialized();
      await HiveDb.instance.appPrefsBox.put(_videoHoldSpeedKey, safe);
      await HiveDb.instance.appPrefsBox.flush();
    } catch (_) {}
  }
}
