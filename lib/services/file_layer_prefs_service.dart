import 'dart:convert';

import 'hive_db.dart';
import 'shared_suite_sync_service.dart';

/// Persisted per-file layer visibility, locks, and Excel sheet protection/hide state.
/// Stored locally in Hive so untouched OpenXML files remain byte-for-byte intact.
class FileLayerPrefs {
  final Set<String> lockedIds;
  final Set<String> hiddenIds;
  final bool sheetLocked;
  final Set<int> hiddenRows;
  final Set<int> hiddenCols;

  const FileLayerPrefs({
    this.lockedIds = const <String>{},
    this.hiddenIds = const <String>{},
    this.sheetLocked = false,
    this.hiddenRows = const <int>{},
    this.hiddenCols = const <int>{},
  });

  FileLayerPrefs copyWith({
    Set<String>? lockedIds,
    Set<String>? hiddenIds,
    bool? sheetLocked,
    Set<int>? hiddenRows,
    Set<int>? hiddenCols,
  }) {
    return FileLayerPrefs(
      lockedIds: lockedIds ?? Set<String>.from(this.lockedIds),
      hiddenIds: hiddenIds ?? Set<String>.from(this.hiddenIds),
      sheetLocked: sheetLocked ?? this.sheetLocked,
      hiddenRows: hiddenRows ?? Set<int>.from(this.hiddenRows),
      hiddenCols: hiddenCols ?? Set<int>.from(this.hiddenCols),
    );
  }

  Map<String, dynamic> toJson() => {
        'lockedIds': lockedIds.toList(),
        'hiddenIds': hiddenIds.toList(),
        'sheetLocked': sheetLocked,
        'hiddenRows': hiddenRows.toList(),
        'hiddenCols': hiddenCols.toList(),
      };

  factory FileLayerPrefs.fromJson(Map<String, dynamic> json) {
    final locked = (json['lockedIds'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toSet() ??
        <String>{};
    final hidden = (json['hiddenIds'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toSet() ??
        <String>{};
    final rows = (json['hiddenRows'] as List<dynamic>?)
            ?.map((e) => e is num ? e.toInt() : int.tryParse(e.toString()) ?? -1)
            .where((e) => e >= 0)
            .toSet() ??
        <int>{};
    final cols = (json['hiddenCols'] as List<dynamic>?)
            ?.map((e) => e is num ? e.toInt() : int.tryParse(e.toString()) ?? -1)
            .where((e) => e >= 0)
            .toSet() ??
        <int>{};
    return FileLayerPrefs(
      lockedIds: locked,
      hiddenIds: hidden,
      sheetLocked: json['sheetLocked'] == true,
      hiddenRows: rows,
      hiddenCols: cols,
    );
  }
}

/// Singleton Hive store persisting per-file layer locks, visibility toggles,
/// Excel sheet lock, and hidden rows/columns keyed by `item.stableKey`.
class FileLayerPrefsService {
  FileLayerPrefsService._();
  static final FileLayerPrefsService instance = FileLayerPrefsService._();

  static const String _storageKey = 'file_layer_prefs_v1';

  Future<Map<String, dynamic>> _readAll() async {
    Map<String, dynamic> local = <String, dynamic>{};
    await HiveDb.instance.ensureInitialized();
    final raw = HiveDb.instance.appPrefsBox.get(_storageKey);
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) local = decoded;
      } catch (_) {}
    }

    if (!SharedSuiteSyncService.instance.isSupported) return local;
    try {
      final merged = await SharedSuiteSyncService.instance.syncMapStore(
        storeName: SharedSuiteSyncService.storeFileLayerPrefs,
        localMap: local,
      );
      await _writeAllLocalOnly(merged);
      return merged;
    } catch (_) {
      return local;
    }
  }

  Future<void> _writeAllLocalOnly(Map<String, dynamic> map) async {
    await HiveDb.instance.ensureInitialized();
    await HiveDb.instance.appPrefsBox.put(_storageKey, jsonEncode(map));
    await HiveDb.instance.appPrefsBox.flush();
  }

  Future<FileLayerPrefs> load(String fileKey) async {
    if (fileKey.isEmpty) return const FileLayerPrefs();
    final all = await _readAll();
    final entry = all[fileKey];
    if (entry is Map) {
      return FileLayerPrefs.fromJson(Map<String, dynamic>.from(entry));
    }
    return const FileLayerPrefs();
  }

  Future<void> save(String fileKey, FileLayerPrefs prefs) async {
    if (fileKey.isEmpty) return;
    final all = await _readAll();
    final json = prefs.toJson();
    all[fileKey] = json;
    await _writeAllLocalOnly(all);
    await SharedSuiteSyncService.instance.upsertMapEntry(
      storeName: SharedSuiteSyncService.storeFileLayerPrefs,
      key: fileKey,
      value: json,
      remove: false,
    );
  }

  Future<FileLayerPrefs> toggleLock(String fileKey, String layerId) async {
    final current = await load(fileKey);
    final next = Set<String>.from(current.lockedIds);
    if (next.contains(layerId)) {
      next.remove(layerId);
    } else {
      next.add(layerId);
    }
    final updated = current.copyWith(lockedIds: next);
    await save(fileKey, updated);
    return updated;
  }

  Future<FileLayerPrefs> toggleHide(String fileKey, String layerId) async {
    final current = await load(fileKey);
    final next = Set<String>.from(current.hiddenIds);
    if (next.contains(layerId)) {
      next.remove(layerId);
    } else {
      next.add(layerId);
    }
    final updated = current.copyWith(hiddenIds: next);
    await save(fileKey, updated);
    return updated;
  }
}
