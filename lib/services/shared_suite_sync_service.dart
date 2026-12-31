import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'media_library_bridge.dart';

/// Shared cross-app local sync status returned from Android (`Download/Ibadia/.sync/`).
class SharedSyncStatus {
  final bool supported;
  final bool hasAccess;
  final String rootPath;

  const SharedSyncStatus({
    required this.supported,
    required this.hasAccess,
    this.rootPath = '',
  });

  bool get needsAccessBanner => supported && !hasAccess;
}

/// Persists and merges **Whiteboard** and **AnyFile** JSON stores inside the shared
/// device folder (`Download/Ibadia/.sync/<store>.json`) so changes made in the main
/// **Ibadia** app and standalone **Whiteboard** / **AnyFile** apps stay unified and
/// survive uninstalling any individual app.
///
/// On Web PWA, same-origin IndexedDB (Hive) is already shared across routes, so
/// calls degrade cleanly to local-only no-ops.
class SharedSuiteSyncService {
  SharedSuiteSyncService._();
  static final SharedSuiteSyncService instance = SharedSuiteSyncService._();

  static const int _schemaVersion = 1;
  static const int _tombstoneRetentionMs = 90 * 24 * 60 * 60 * 1000;

  static const String storeWhiteboardNotes = 'whiteboard_notes';
  static const String storeAnyFileFolders = 'anyfile_folders';
  static const String storeAnyFileMeta = 'anyfile_meta';
  static const String storeAnyFileTrash = 'anyfile_trash';
  static const String storePdfAnnotations = 'pdf_annotations';
  static const String storePdfMasks = 'pdf_masks';
  static const String storePdfInkDrafts = 'pdf_ink_drafts';
  static const String storePdfCustomColors = 'pdf_custom_colors';
  static const String storeFileLayerPrefs = 'file_layer_prefs';

  final ValueNotifier<bool> needsStorageAccessNotifier =
      ValueNotifier<bool>(false);

  bool get isSupported => !kIsWeb && MediaLibraryBridge.instance.isNativeAutoScanSupported;

  Future<SharedSyncStatus> refreshStatus() async {
    if (!isSupported) {
      needsStorageAccessNotifier.value = false;
      return const SharedSyncStatus(supported: false, hasAccess: true);
    }
    try {
      final raw = await MediaLibraryBridge.instance.getSharedSyncStatus();
      final supported = (raw['supported'] as bool?) ?? false;
      final hasAccess = (raw['hasAccess'] as bool?) ?? false;
      final rootPath = (raw['rootPath'] as String?) ?? '';
      needsStorageAccessNotifier.value = supported && !hasAccess;
      return SharedSyncStatus(
        supported: supported,
        hasAccess: hasAccess,
        rootPath: rootPath,
      );
    } catch (_) {
      return const SharedSyncStatus(supported: false, hasAccess: false);
    }
  }

  /// Reads raw envelope map from `Download/Ibadia/.sync/<storeName>.json`.
  Future<Map<String, dynamic>?> _readEnvelope(String storeName) async {
    if (!isSupported) return null;
    try {
      final raw = await MediaLibraryBridge.instance.readSharedSyncJson(storeName);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<bool> _writeEnvelope(
    String storeName,
    Map<String, dynamic> envelope,
  ) async {
    if (!isSupported) return false;
    try {
      final ok = await MediaLibraryBridge.instance.writeSharedSyncJson(
        storeName,
        jsonEncode(envelope),
      );
      if (!ok) {
        unawaitedRefreshAccessHint();
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  void unawaitedRefreshAccessHint() {
    refreshStatus();
  }

  Map<String, int> _parseIntMap(dynamic raw) {
    final out = <String, int>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        if (k is String && v is num) {
          out[k] = v.toInt();
        }
      });
    }
    return out;
  }

  Map<String, int> _pruneTombstones(Map<String, int> deleted, int nowMs) {
    final cutoff = nowMs - _tombstoneRetentionMs;
    final out = <String, int>{};
    deleted.forEach((id, ts) {
      if (ts >= cutoff) out[id] = ts;
    });
    return out;
  }

  /// Merges a list of entity maps keyed by `id` (with `updatedAtMs` / fallback `timestampKey`)
  /// against the shared store JSON using tombstone-aware last-write-wins semantics.
  ///
  /// Returns the merged list and whether the shared file needs to be rewritten.
  Future<List<Map<String, dynamic>>> syncListStore({
    required String storeName,
    required List<Map<String, dynamic>> localItems,
    String idKey = 'id',
    String timestampKey = 'updatedAtMs',
    Set<String> pendingDeletedIds = const <String>{},
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final env = await _readEnvelope(storeName);

    final sharedItemsRaw = (env?['items'] as List<dynamic>?) ?? const [];
    final deleted = _pruneTombstones(_parseIntMap(env?['deleted']), nowMs);
    for (final delId in pendingDeletedIds) {
      final prev = deleted[delId] ?? 0;
      if (nowMs > prev) deleted[delId] = nowMs;
    }

    final merged = <String, Map<String, dynamic>>{};
    int tsOf(Map<String, dynamic> m) {
      final v = m[timestampKey];
      if (v is num) return v.toInt();
      final fallback = m['deletedAtMs'] ?? m['createdAtMs'];
      if (fallback is num) return fallback.toInt();
      return 0;
    }

    void consider(Map<String, dynamic> item) {
      final id = (item[idKey] as String?) ?? '';
      if (id.isEmpty) return;
      final itemTs = tsOf(item);
      final delTs = deleted[id];
      if (delTs != null && delTs >= itemTs) return;
      final existing = merged[id];
      if (existing == null || itemTs >= tsOf(existing)) {
        merged[id] = item;
      }
    }

    for (final raw in sharedItemsRaw) {
      if (raw is Map) {
        consider(Map<String, dynamic>.from(raw));
      }
    }
    for (final item in localItems) {
      consider(item);
    }

    final result = merged.values.toList();
    if (isSupported && (env == null || pendingDeletedIds.isNotEmpty || result.length != sharedItemsRaw.length)) {
      await _writeEnvelope(storeName, {
        'version': _schemaVersion,
        'updatedAtMs': nowMs,
        'items': result,
        'deleted': deleted,
      });
    }
    return result;
  }

  /// Persists the complete list snapshot for [storeName] along with any newly deleted IDs.
  Future<void> writeListStore({
    required String storeName,
    required List<Map<String, dynamic>> items,
    Set<String> deletedIds = const <String>{},
    int? deletedAtMs,
  }) async {
    if (!isSupported) return;
    final nowMs = deletedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    final env = await _readEnvelope(storeName);
    final deleted = _pruneTombstones(_parseIntMap(env?['deleted']), nowMs);
    for (final id in deletedIds) {
      if (id.isNotEmpty) {
        deleted[id] = nowMs;
      }
    }
    // If an ID is explicitly present in items again (e.g. restored from trash), clear its tombstone.
    for (final item in items) {
      final id = item['id'];
      if (id is String && id.isNotEmpty && deleted.containsKey(id)) {
        final itemTs = (item['updatedAtMs'] as num?)?.toInt() ?? nowMs;
        if (itemTs >= (deleted[id] ?? 0)) {
          deleted.remove(id);
        }
      }
    }
    await _writeEnvelope(storeName, {
      'version': _schemaVersion,
      'updatedAtMs': nowMs,
      'items': items,
      'deleted': deleted,
    });
  }

  /// Merges a key -> value JSON map store using per-entry `entryUpdatedAt` timestamps
  /// and tombstones so editing one PDF's mask in Ibadia and another PDF's star in AnyFile
  /// never overwrite each other.
  Future<Map<String, dynamic>> syncMapStore({
    required String storeName,
    required Map<String, dynamic> localMap,
    Map<String, int> localTimestamps = const <String, int>{},
  }) async {
    if (!isSupported) return localMap;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final env = await _readEnvelope(storeName);
    if (env == null) {
      // Seed shared store from local Hive data on first run.
      final seedTs = <String, int>{};
      localMap.forEach((k, _) {
        seedTs[k] = localTimestamps[k] ?? nowMs;
      });
      await _writeEnvelope(storeName, {
        'version': _schemaVersion,
        'updatedAtMs': nowMs,
        'entries': localMap,
        'entryUpdatedAt': seedTs,
        'deleted': <String, int>{},
      });
      return localMap;
    }

    final sharedRaw = env['entries'];
    final sharedEntries = sharedRaw is Map
        ? Map<String, dynamic>.from(sharedRaw)
        : <String, dynamic>{};
    final sharedTs = _parseIntMap(env['entryUpdatedAt']);
    final deleted = _pruneTombstones(_parseIntMap(env['deleted']), nowMs);

    final merged = <String, dynamic>{};
    final mergedTs = <String, int>{};
    bool shouldPushBack = false;

    final allKeys = <String>{...sharedEntries.keys, ...localMap.keys};
    for (final k in allKeys) {
      final hasShared = sharedEntries.containsKey(k);
      final hasLocal = localMap.containsKey(k);
      final sTs = sharedTs[k] ?? 0;
      final lTs = localTimestamps[k] ?? 0;
      final delTs = deleted[k];

      if (hasShared && !hasLocal) {
        if (delTs != null && delTs >= sTs) continue;
        merged[k] = sharedEntries[k];
        mergedTs[k] = sTs;
      } else if (!hasShared && hasLocal) {
        if (delTs != null && delTs >= lTs) continue;
        merged[k] = localMap[k];
        mergedTs[k] = lTs > 0 ? lTs : nowMs;
        shouldPushBack = true;
      } else if (hasShared && hasLocal) {
        final winnerTs = lTs > sTs ? lTs : sTs;
        if (delTs != null && delTs >= winnerTs) continue;
        if (lTs > sTs) {
          merged[k] = localMap[k];
          mergedTs[k] = lTs;
          shouldPushBack = true;
        } else {
          merged[k] = sharedEntries[k];
          mergedTs[k] = sTs;
        }
      }
    }

    if (shouldPushBack) {
      await _writeEnvelope(storeName, {
        'version': _schemaVersion,
        'updatedAtMs': nowMs,
        'entries': merged,
        'entryUpdatedAt': mergedTs,
        'deleted': deleted,
      });
    }
    return merged;
  }

  /// Writes a single updated key (or removes it with a tombstone) in a shared map store.
  Future<void> upsertMapEntry({
    required String storeName,
    required String key,
    dynamic value,
    required bool remove,
    int? updatedAtMs,
  }) async {
    if (!isSupported || key.isEmpty) return;
    final nowMs = updatedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    final env = await _readEnvelope(storeName);
    final entries = (env?['entries'] is Map)
        ? Map<String, dynamic>.from(env!['entries'] as Map)
        : <String, dynamic>{};
    final entryTs = _parseIntMap(env?['entryUpdatedAt']);
    final deleted = _pruneTombstones(_parseIntMap(env?['deleted']), nowMs);

    if (remove) {
      entries.remove(key);
      entryTs.remove(key);
      deleted[key] = nowMs;
    } else {
      entries[key] = value;
      entryTs[key] = nowMs;
      deleted.remove(key);
    }

    await _writeEnvelope(storeName, {
      'version': _schemaVersion,
      'updatedAtMs': nowMs,
      'entries': entries,
      'entryUpdatedAt': entryTs,
      'deleted': deleted,
    });
  }

  /// Reads a simple timestamped value store (e.g. `pdf_custom_colors`).
  Future<dynamic> readValueStore(String storeName) async {
    final env = await _readEnvelope(storeName);
    return env?['value'];
  }

  /// Writes a simple timestamped value store.
  Future<void> writeValueStore(String storeName, dynamic value) async {
    if (!isSupported) return;
    await _writeEnvelope(storeName, {
      'version': _schemaVersion,
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      'value': value,
    });
  }
}
