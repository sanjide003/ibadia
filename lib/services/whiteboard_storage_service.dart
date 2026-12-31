import 'dart:convert';

import 'digital_ink_types.dart';
import 'hive_db.dart';
import 'local_bytes_store.dart';
import 'shared_suite_sync_service.dart';

class SavedWhiteboardSpan {
  final String text;
  final String language;
  final double fontSize;
  final int colorValue;
  final bool isBold;

  const SavedWhiteboardSpan({
    required this.text,
    required this.language,
    required this.fontSize,
    required this.colorValue,
    required this.isBold,
  });

  Map<String, dynamic> toJson() => {
        'text': text,
        'language': language,
        'fontSize': fontSize,
        'colorValue': colorValue,
        'isBold': isBold,
      };

  factory SavedWhiteboardSpan.fromJson(Map<String, dynamic> json) {
    return SavedWhiteboardSpan(
      text: (json['text'] as String?) ?? '',
      language: (json['language'] as String?) ?? 'arabiMalayalam',
      fontSize: ((json['fontSize'] as num?) ?? 38.0).toDouble(),
      colorValue: ((json['colorValue'] as num?) ?? 0xFF111827).toInt(),
      isBold: (json['isBold'] as bool?) ?? true,
    );
  }
}

class SavedWhiteboardLine {
  final String id;
  final int indentLevel;
  final String listKind;
  final int listNumber;
  final String primaryLanguage;
  final String? textAlign;
  final List<SavedWhiteboardSpan> spans;

  const SavedWhiteboardLine({
    required this.id,
    this.indentLevel = 0,
    this.listKind = 'none',
    this.listNumber = 1,
    required this.primaryLanguage,
    this.textAlign,
    this.spans = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'indentLevel': indentLevel,
        'listKind': listKind,
        'listNumber': listNumber,
        'primaryLanguage': primaryLanguage,
        if (textAlign != null) 'textAlign': textAlign,
        'spans': spans.map((s) => s.toJson()).toList(),
      };

  factory SavedWhiteboardLine.fromJson(Map<String, dynamic> json) {
    final rawSpans = (json['spans'] as List<dynamic>?) ?? const [];
    return SavedWhiteboardLine(
      id: (json['id'] as String?) ?? 'line_0',
      indentLevel: ((json['indentLevel'] as num?) ?? 0).toInt(),
      listKind: (json['listKind'] as String?) ?? 'none',
      listNumber: ((json['listNumber'] as num?) ?? 1).toInt(),
      primaryLanguage:
          (json['primaryLanguage'] as String?) ?? 'arabiMalayalam',
      textAlign: json['textAlign'] as String?,
      spans: rawSpans
          .whereType<Map>()
          .map(
            (e) => SavedWhiteboardSpan.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(),
    );
  }
}

class SavedWhiteboardStroke {
  final List<List<double>> points;
  final int colorValue;
  final double width;

  const SavedWhiteboardStroke({
    required this.points,
    required this.colorValue,
    required this.width,
  });

  Map<String, dynamic> toJson() => {
        'points': points,
        'colorValue': colorValue,
        'width': width,
      };

  factory SavedWhiteboardStroke.fromJson(Map<String, dynamic> json) {
    final rawPts = (json['points'] as List<dynamic>?) ?? const [];
    final parsed = <List<double>>[];
    for (final pt in rawPts) {
      if (pt is List && pt.length >= 2) {
        parsed.add([
          ((pt[0] as num?) ?? 0).toDouble(),
          ((pt[1] as num?) ?? 0).toDouble(),
        ]);
      }
    }
    return SavedWhiteboardStroke(
      points: parsed,
      colorValue: ((json['colorValue'] as num?) ?? 0xFF111827).toInt(),
      width: ((json['width'] as num?) ?? 3.8).toDouble(),
    );
  }
}

class SavedWhiteboardImage {
  final String id;
  final String sourceRef;
  final double x;
  final double y;
  final double width;
  final double height;
  final double cropLeft;
  final double cropTop;
  final double cropRight;
  final double cropBottom;
  final double rotationDeg;
  final bool flipX;
  final String filterPreset;
  final double brightness;
  final double contrast;
  final double saturation;
  final double warmth;
  final bool grayscale;

  const SavedWhiteboardImage({
    required this.id,
    required this.sourceRef,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.cropLeft = 0.0,
    this.cropTop = 0.0,
    this.cropRight = 1.0,
    this.cropBottom = 1.0,
    this.rotationDeg = 0.0,
    this.flipX = false,
    this.filterPreset = 'original',
    this.brightness = 0.0,
    this.contrast = 0.0,
    this.saturation = 0.0,
    this.warmth = 0.0,
    this.grayscale = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourceRef': sourceRef,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'cropLeft': cropLeft,
        'cropTop': cropTop,
        'cropRight': cropRight,
        'cropBottom': cropBottom,
        'rotationDeg': rotationDeg,
        'flipX': flipX,
        'filterPreset': filterPreset,
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'warmth': warmth,
        'grayscale': grayscale,
      };

  factory SavedWhiteboardImage.fromJson(Map<String, dynamic> json) {
    final double cl = ((json['cropLeft'] as num?) ?? 0.0).toDouble().clamp(0.0, 0.98);
    final double ct = ((json['cropTop'] as num?) ?? 0.0).toDouble().clamp(0.0, 0.98);
    final double cr = ((json['cropRight'] as num?) ?? 1.0).toDouble().clamp(cl + 0.02, 1.0);
    final double cb = ((json['cropBottom'] as num?) ?? 1.0).toDouble().clamp(ct + 0.02, 1.0);
    return SavedWhiteboardImage(
      id: (json['id'] as String?) ?? 'img_${DateTime.now().millisecondsSinceEpoch}',
      sourceRef: (json['sourceRef'] as String?) ?? '',
      x: ((json['x'] as num?) ?? 24.0).toDouble(),
      y: ((json['y'] as num?) ?? 24.0).toDouble(),
      width: ((json['width'] as num?) ?? 260.0).toDouble().clamp(24.0, 4000.0),
      height: ((json['height'] as num?) ?? 200.0).toDouble().clamp(24.0, 4000.0),
      cropLeft: cl,
      cropTop: ct,
      cropRight: cr,
      cropBottom: cb,
      rotationDeg: ((json['rotationDeg'] as num?) ?? 0.0).toDouble(),
      flipX: (json['flipX'] as bool?) ?? false,
      filterPreset: (json['filterPreset'] as String?) ?? 'original',
      brightness: ((json['brightness'] as num?) ?? 0.0).toDouble().clamp(-1.0, 1.0),
      contrast: ((json['contrast'] as num?) ?? 0.0).toDouble().clamp(-1.0, 1.0),
      saturation: ((json['saturation'] as num?) ?? 0.0).toDouble().clamp(-1.0, 1.0),
      warmth: ((json['warmth'] as num?) ?? 0.0).toDouble().clamp(-1.0, 1.0),
      grayscale: (json['grayscale'] as bool?) ?? false,
    );
  }
}

class SavedWhiteboardNote {
  final String id;
  final String title;
  final String activeLanguage;
  final bool darkBoard;
  final bool showGrid;
  final List<SavedWhiteboardLine> lines;
  final List<SavedWhiteboardStroke> strokes;
  final List<SavedWhiteboardImage> images;
  final int createdAtMs;
  final int updatedAtMs;

  const SavedWhiteboardNote({
    required this.id,
    required this.title,
    required this.activeLanguage,
    required this.darkBoard,
    required this.showGrid,
    required this.lines,
    required this.strokes,
    this.images = const [],
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  String get previewText {
    for (final line in lines) {
      final joined = line.spans.map((s) => s.text).join().trim();
      if (joined.isNotEmpty) return joined;
    }
    return '';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'activeLanguage': activeLanguage,
        'darkBoard': darkBoard,
        'showGrid': showGrid,
        'lines': lines.map((l) => l.toJson()).toList(),
        'strokes': strokes.map((s) => s.toJson()).toList(),
        if (images.isNotEmpty)
          'images': images.map((im) => im.toJson()).toList(),
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
      };

  factory SavedWhiteboardNote.fromJson(Map<String, dynamic> json) {
    final rawLines = (json['lines'] as List<dynamic>?) ?? const [];
    final rawStrokes = (json['strokes'] as List<dynamic>?) ?? const [];
    final rawImages = (json['images'] as List<dynamic>?) ?? const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    return SavedWhiteboardNote(
      id: (json['id'] as String?) ?? 'wb_$now',
      title: (json['title'] as String?) ?? 'Untitled 1',
      activeLanguage:
          (json['activeLanguage'] as String?) ?? 'arabiMalayalam',
      darkBoard: (json['darkBoard'] as bool?) ?? false,
      showGrid: (json['showGrid'] as bool?) ?? true,
      lines: rawLines
          .whereType<Map>()
          .map(
            (e) => SavedWhiteboardLine.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(),
      strokes: rawStrokes
          .whereType<Map>()
          .map(
            (e) =>
                SavedWhiteboardStroke.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList(),
      images: rawImages
          .whereType<Map>()
          .map(
            (e) =>
                SavedWhiteboardImage.fromJson(Map<String, dynamic>.from(e)),
          )
          .where((im) => im.sourceRef.isNotEmpty)
          .toList(),
      createdAtMs: ((json['createdAtMs'] as num?) ?? now).toInt(),
      updatedAtMs: ((json['updatedAtMs'] as num?) ?? now).toInt(),
    );
  }

  SavedWhiteboardNote copyWith({
    String? title,
    String? activeLanguage,
    bool? darkBoard,
    bool? showGrid,
    List<SavedWhiteboardLine>? lines,
    List<SavedWhiteboardStroke>? strokes,
    List<SavedWhiteboardImage>? images,
    int? updatedAtMs,
  }) {
    return SavedWhiteboardNote(
      id: id,
      title: title ?? this.title,
      activeLanguage: activeLanguage ?? this.activeLanguage,
      darkBoard: darkBoard ?? this.darkBoard,
      showGrid: showGrid ?? this.showGrid,
      lines: lines ?? this.lines,
      strokes: strokes ?? this.strokes,
      images: images ?? this.images,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }
}

class WhiteboardStorageService {
  WhiteboardStorageService._();

  static const String _storageKey = 'whiteboard_saved_notes_v1';

  static WhiteboardLanguage parseLanguage(String name) {
    for (final lang in WhiteboardLanguage.values) {
      if (lang.name == name) return lang;
    }
    return WhiteboardLanguage.arabiMalayalam;
  }

  static String nextUntitledTitle(List<SavedWhiteboardNote> existing) {
    final regex = RegExp(r'^untitled\s+(\d+)$', caseSensitive: false);
    int maxNum = 0;
    for (final note in existing) {
      final match = regex.firstMatch(note.title.trim());
      if (match != null) {
        final parsed = int.tryParse(match.group(1) ?? '');
        if (parsed != null && parsed > maxNum) {
          maxNum = parsed;
        }
      }
    }
    return 'Untitled ${maxNum + 1}';
  }

  static Future<List<SavedWhiteboardNote>> _loadLocalNotes() async {
    try {
      await HiveDb.instance.ensureInitialized();
      final raw = HiveDb.instance.appPrefsBox.get(_storageKey);
      if (raw is! String || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final notes = decoded
          .whereType<Map>()
          .map(
            (item) => SavedWhiteboardNote.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList();
      notes.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      return notes;
    } catch (_) {
      return const [];
    }
  }

  static Future<List<SavedWhiteboardImage>> _migrateLegacyImageRefs(
    List<SavedWhiteboardImage> images,
  ) async {
    if (!SharedSuiteSyncService.instance.isSupported || images.isEmpty) {
      return images;
    }
    final out = <SavedWhiteboardImage>[];
    for (final im in images) {
      if (im.sourceRef.startsWith('file:')) {
        try {
          final bytes = await loadWhiteboardImageBytes(im.sourceRef);
          if (bytes != null && bytes.isNotEmpty) {
            final dot = im.sourceRef.lastIndexOf('.');
            final ext = (dot > 0 && dot + 1 < im.sourceRef.length)
                ? im.sourceRef.substring(dot + 1)
                : 'png';
            final newRef = await persistWhiteboardImageBytes(
              id: im.id,
              bytes: bytes,
              extension: ext,
            );
            out.add(
              SavedWhiteboardImage(
                id: im.id,
                sourceRef: newRef,
                x: im.x,
                y: im.y,
                width: im.width,
                height: im.height,
                cropLeft: im.cropLeft,
                cropTop: im.cropTop,
                cropRight: im.cropRight,
                cropBottom: im.cropBottom,
                rotationDeg: im.rotationDeg,
                flipX: im.flipX,
                filterPreset: im.filterPreset,
                brightness: im.brightness,
                contrast: im.contrast,
                saturation: im.saturation,
                warmth: im.warmth,
                grayscale: im.grayscale,
              ),
            );
            continue;
          }
        } catch (_) {}
      }
      out.add(im);
    }
    return out;
  }

  static Future<List<SavedWhiteboardNote>> loadNotes() async {
    final local = await _loadLocalNotes();
    if (!SharedSuiteSyncService.instance.isSupported) return local;
    try {
      final mergedMaps = await SharedSuiteSyncService.instance.syncListStore(
        storeName: SharedSuiteSyncService.storeWhiteboardNotes,
        localItems: local.map((n) => n.toJson()).toList(),
      );
      final notes = mergedMaps
          .map((m) => SavedWhiteboardNote.fromJson(m))
          .toList()
        ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      await _persistLocalOnly(notes);
      return notes;
    } catch (_) {
      return local;
    }
  }

  static Future<void> _persistLocalOnly(List<SavedWhiteboardNote> notes) async {
    await HiveDb.instance.ensureInitialized();
    final encoded = jsonEncode(notes.map((n) => n.toJson()).toList());
    await HiveDb.instance.appPrefsBox.put(_storageKey, encoded);
    await HiveDb.instance.appPrefsBox.flush();
  }

  static Future<void> _persistNotes(
    List<SavedWhiteboardNote> notes, {
    Set<String> deletedIds = const <String>{},
  }) async {
    await _persistLocalOnly(notes);
    await SharedSuiteSyncService.instance.writeListStore(
      storeName: SharedSuiteSyncService.storeWhiteboardNotes,
      items: notes.map((n) => n.toJson()).toList(),
      deletedIds: deletedIds,
    );
  }

  static Future<SavedWhiteboardNote> saveNewNote({
    required String rawTitle,
    required WhiteboardLanguage activeLanguage,
    required bool darkBoard,
    required bool showGrid,
    required List<SavedWhiteboardLine> lines,
    required List<SavedWhiteboardStroke> strokes,
    List<SavedWhiteboardImage> images = const [],
  }) async {
    final current = List<SavedWhiteboardNote>.from(await loadNotes());
    final cleanTitle = rawTitle.trim().isNotEmpty
        ? rawTitle.trim()
        : nextUntitledTitle(current);
    final migratedImages = await _migrateLegacyImageRefs(images);
    final now = DateTime.now().millisecondsSinceEpoch;
    final note = SavedWhiteboardNote(
      id: 'wb_${now}_${current.length + 1}',
      title: cleanTitle,
      activeLanguage: activeLanguage.name,
      darkBoard: darkBoard,
      showGrid: showGrid,
      lines: lines,
      strokes: strokes,
      images: migratedImages,
      createdAtMs: now,
      updatedAtMs: now,
    );
    current.insert(0, note);
    await _persistNotes(current);
    return note;
  }

  static Future<SavedWhiteboardNote> updateNote({
    required String id,
    required String rawTitle,
    required WhiteboardLanguage activeLanguage,
    required bool darkBoard,
    required bool showGrid,
    required List<SavedWhiteboardLine> lines,
    required List<SavedWhiteboardStroke> strokes,
    List<SavedWhiteboardImage> images = const [],
  }) async {
    final current = List<SavedWhiteboardNote>.from(await loadNotes());
    final idx = current.indexWhere((n) => n.id == id);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (idx < 0) {
      return saveNewNote(
        rawTitle: rawTitle,
        activeLanguage: activeLanguage,
        darkBoard: darkBoard,
        showGrid: showGrid,
        lines: lines,
        strokes: strokes,
        images: images,
      );
    }
    final migratedImages = await _migrateLegacyImageRefs(images);
    final existing = current[idx];
    final cleanTitle =
        rawTitle.trim().isNotEmpty ? rawTitle.trim() : existing.title;
    final updated = existing.copyWith(
      title: cleanTitle,
      activeLanguage: activeLanguage.name,
      darkBoard: darkBoard,
      showGrid: showGrid,
      lines: lines,
      strokes: strokes,
      images: migratedImages,
      updatedAtMs: now,
    );
    current.removeAt(idx);
    current.insert(0, updated);
    await _persistNotes(current);
    return updated;
  }

  static Future<List<SavedWhiteboardNote>> renameNote({
    required String id,
    required String newTitle,
  }) async {
    final current = List<SavedWhiteboardNote>.from(await loadNotes());
    final idx = current.indexWhere((n) => n.id == id);
    if (idx >= 0 && newTitle.trim().isNotEmpty) {
      current[idx] = current[idx].copyWith(
        title: newTitle.trim(),
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      current.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      await _persistNotes(current);
    }
    return current;
  }

  static Future<List<SavedWhiteboardNote>> deleteNote(String id) async {
    final current = List<SavedWhiteboardNote>.from(await loadNotes());
    current.removeWhere((n) => n.id == id);
    await _persistNotes(current, deletedIds: {id});
    return current;
  }
}
