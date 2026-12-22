import 'dart:convert';

import 'hive_db.dart';
import 'media_library_models.dart';

/// Persists virtual folders, stars, custom display names, resume positions,
/// and normalized per-page PDF pen annotations in Hive.
class MediaLibraryService {
  MediaLibraryService._();
  static final MediaLibraryService instance = MediaLibraryService._();

  static const String _foldersKey = 'media_folders_v1';
  static const String _metaKey = 'media_item_meta_v1';
  static const String _annotationsKey = 'pdf_annotations_v1';

  // Web session memory cache for manually imported PDFs & Videos.
  final List<MediaLibraryItem> _importedItems = [];
  List<MediaLibraryItem> get importedItems => List.unmodifiable(_importedItems);

  void rememberImportedItem(MediaLibraryItem item) {
    _importedItems.removeWhere((e) => e.stableKey == item.stableKey);
    _importedItems.insert(0, item);
  }

  // ----- Folders -----

  Future<List<MediaFolder>> loadFolders() async {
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

  Future<void> _saveFolders(List<MediaFolder> folders) async {
    await HiveDb.instance.ensureInitialized();
    await HiveDb.instance.appPrefsBox.put(
      _foldersKey,
      jsonEncode(folders.map((f) => f.toJson()).toList()),
    );
    await HiveDb.instance.appPrefsBox.flush();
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
    await _saveFolders(folders);

    final metaMap = Map<String, MediaItemMeta>.from(await loadAllMeta());
    bool changed = false;
    for (final entry in metaMap.entries.toList()) {
      final hasAny = entry.value.folderIds.any(toRemove.contains);
      if (hasAny) {
        metaMap[entry.key] = entry.value.copyWith(
          folderIds: entry.value.folderIds
              .where((id) => !toRemove.contains(id))
              .toList(),
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        changed = true;
      }
    }
    if (changed) {
      await _saveAllMeta(metaMap);
    }
    return folders;
  }

  // ----- Item Metadata (Custom Name, Star, Folders, Resume Position) -----

  Future<Map<String, MediaItemMeta>> loadAllMeta() async {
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

  Future<void> _saveAllMeta(Map<String, MediaItemMeta> map) async {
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
    final next = transform(current).copyWith(
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    all[itemKey] = next;
    await _saveAllMeta(all);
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
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_annotationsKey);
      if (raw is! String || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, List<PdfPageStroke>>{};
      decoded.forEach((k, v) {
        if (k is String && v is List) {
          out[k] = v
              .whereType<Map>()
              .map((e) => PdfPageStroke.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      });
      return out;
    } catch (_) {
      return {};
    }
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
    await HiveDb.instance.ensureInitialized();
    final encoded = <String, dynamic>{};
    all.forEach((k, v) {
      encoded[k] = v.map((s) => s.toJson()).toList();
    });
    await HiveDb.instance.appPrefsBox.put(_annotationsKey, jsonEncode(encoded));
    await HiveDb.instance.appPrefsBox.flush();
  }
}
