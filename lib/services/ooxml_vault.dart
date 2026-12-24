import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Single relationship entry from an OOXML `.rels` XML file.
class OoxmlRel {
  final String id;
  final String type;
  final String target;
  final String resolvedPath;
  final bool isExternal;

  const OoxmlRel({
    required this.id,
    required this.type,
    required this.target,
    required this.resolvedPath,
    this.isExternal = false,
  });
}

/// Resolved Office theme palette from `theme1.xml` (shared across XLSX, DOCX, PPTX).
class OoxmlThemePalette {
  final Map<String, int> colors; // key -> ARGB 0xFFRRGGBB

  const OoxmlThemePalette(this.colors);

  static const OoxmlThemePalette fallback = OoxmlThemePalette({
    'dk1': 0xFF000000,
    'lt1': 0xFFFFFFFF,
    'dk2': 0xFF1F497D,
    'lt2': 0xFFEEECE1,
    'tx1': 0xFF000000,
    'bg1': 0xFFFFFFFF,
    'tx2': 0xFF1F497D,
    'bg2': 0xFFEEECE1,
    'accent1': 0xFF4F81BD,
    'accent2': 0xFFC0504D,
    'accent3': 0xFF9BBB59,
    'accent4': 0xFF8064A2,
    'accent5': 0xFF4BACC6,
    'accent6': 0xFFF79646,
    'hlink': 0xFF0000FF,
    'folHlink': 0xFF800080,
  });

  /// Parses `xl/theme/theme1.xml`, `word/theme/theme1.xml`, or `ppt/theme/theme1.xml`.
  factory OoxmlThemePalette.fromXml(XmlDocument? doc) {
    if (doc == null) return fallback;
    final map = Map<String, int>.from(fallback.colors);
    final clrScheme = doc.findAllElements('a:clrScheme').toList();
    final root = clrScheme.isNotEmpty ? clrScheme.first : null;
    if (root == null) return OoxmlThemePalette(map);

    for (final child in root.childElements) {
      final slot = child.name.local;
      final rgb = child.findElements('a:srgbClr').toList();
      final sys = child.findElements('a:sysClr').toList();
      int? argb;
      if (rgb.isNotEmpty) {
        argb = parseHexColor(rgb.first.getAttribute('val'));
      } else if (sys.isNotEmpty) {
        argb = parseHexColor(
          sys.first.getAttribute('lastClr') ?? sys.first.getAttribute('val'),
        );
      }
      if (argb != null) map[slot] = argb;
    }
    // Map standard OOXML color aliases
    if (map.containsKey('dk1')) map['tx1'] = map['dk1']!;
    if (map.containsKey('lt1')) map['bg1'] = map['lt1']!;
    if (map.containsKey('dk2')) map['tx2'] = map['dk2']!;
    if (map.containsKey('lt2')) map['bg2'] = map['lt2']!;
    return OoxmlThemePalette(map);
  }

  /// Resolves Excel indexed theme index (0..11) to ARGB integer.
  int? byExcelIndex(int idx) {
    switch (idx) {
      case 0:
        return colors['lt1'];
      case 1:
        return colors['dk1'];
      case 2:
        return colors['lt2'];
      case 3:
        return colors['dk2'];
      case 4:
        return colors['accent1'];
      case 5:
        return colors['accent2'];
      case 6:
        return colors['accent3'];
      case 7:
        return colors['accent4'];
      case 8:
        return colors['accent5'];
      case 9:
        return colors['accent6'];
      case 10:
        return colors['hlink'];
      case 11:
        return colors['folHlink'];
      default:
        return null;
    }
  }

  int? bySchemeName(String name) => colors[name];

  /// Applies ECMA-376 Excel/Drawing tint (-1.0 .. +1.0) to an ARGB color.
  static int applyTint(int argb, double tint) {
    if (tint.abs() < 0.0001) return argb;
    final a = (argb >> 24) & 0xFF;
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    int adj(int c) {
      if (tint < 0) {
        return (c * (1.0 + tint)).round().clamp(0, 255);
      } else {
        return (c * (1.0 - tint) + 255.0 * tint).round().clamp(0, 255);
      }
    }

    return (a << 24) | (adj(r) << 16) | (adj(g) << 8) | adj(b);
  }

  /// Applies DrawingML luminance modulation / offset (values in 0..100000).
  static int applyLumModOff(int argb, int? lumMod, int? lumOff) {
    if (lumMod == null && lumOff == null) return argb;
    final a = (argb >> 24) & 0xFF;
    final r = ((argb >> 16) & 0xFF) / 255.0;
    final g = ((argb >> 8) & 0xFF) / 255.0;
    final b = (argb & 0xFF) / 255.0;
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    double l = (maxC + minC) / 2.0;
    double s = 0.0;
    double h = 0.0;
    final d = maxC - minC;
    if (d > 0.00001) {
      s = l > 0.5 ? d / (2.0 - maxC - minC) : d / (maxC + minC);
      if (maxC == r) {
        h = (g - b) / d + (g < b ? 6.0 : 0.0);
      } else if (maxC == g) {
        h = (b - r) / d + 2.0;
      } else {
        h = (r - g) / d + 4.0;
      }
      h /= 6.0;
    }
    if (lumMod != null) l *= (lumMod / 100000.0);
    if (lumOff != null) l += (lumOff / 100000.0);
    l = l.clamp(0.0, 1.0);

    double hue2rgb(double p, double q, double t) {
      var tt = t;
      if (tt < 0) tt += 1;
      if (tt > 1) tt -= 1;
      if (tt < 1 / 6) return p + (q - p) * 6 * tt;
      if (tt < 1 / 2) return q;
      if (tt < 2 / 3) return p + (q - p) * (2 / 3 - tt) * 6;
      return p;
    }

    double nr, ng, nb;
    if (s <= 0.00001) {
      nr = ng = nb = l;
    } else {
      final q = l < 0.5 ? l * (1 + s) : l + s - l * s;
      final p = 2 * l - q;
      nr = hue2rgb(p, q, h + 1 / 3);
      ng = hue2rgb(p, q, h);
      nb = hue2rgb(p, q, h - 1 / 3);
    }
    return (a << 24) |
        ((nr * 255).round().clamp(0, 255) << 16) |
        ((ng * 255).round().clamp(0, 255) << 8) |
        (nb * 255).round().clamp(0, 255);
  }

  /// Resolves a DrawingML color container (`a:solidFill`, `a:rPr`, `a:bg`, etc.) to ARGB.
  int? resolveDrawingColor(XmlElement? container) {
    if (container == null) return null;
    final srgb = container.findElements('a:srgbClr').toList();
    if (srgb.isNotEmpty) {
      final base = parseHexColor(srgb.first.getAttribute('val'));
      if (base == null) return null;
      return _applyDrawingTransforms(base, srgb.first);
    }
    final scheme = container.findElements('a:schemeClr').toList();
    if (scheme.isNotEmpty) {
      final val = scheme.first.getAttribute('val') ?? '';
      final base = bySchemeName(val);
      if (base == null) return null;
      return _applyDrawingTransforms(base, scheme.first);
    }
    final prst = container.findElements('a:prstClr').toList();
    if (prst.isNotEmpty) {
      final pName = (prst.first.getAttribute('val') ?? '').toLowerCase();
      final base = _presetColors[pName];
      if (base != null) return _applyDrawingTransforms(base, prst.first);
    }
    return null;
  }

  int _applyDrawingTransforms(int base, XmlElement el) {
    var col = base;
    final lumModEl = el.findElements('a:lumMod').toList();
    final lumOffEl = el.findElements('a:lumOff').toList();
    if (lumModEl.isNotEmpty || lumOffEl.isNotEmpty) {
      final mod = lumModEl.isNotEmpty
          ? int.tryParse(lumModEl.first.getAttribute('val') ?? '')
          : null;
      final off = lumOffEl.isNotEmpty
          ? int.tryParse(lumOffEl.first.getAttribute('val') ?? '')
          : null;
      col = applyLumModOff(col, mod, off);
    }
    final tintEl = el.findElements('a:tint').toList();
    if (tintEl.isNotEmpty) {
      final tv = int.tryParse(tintEl.first.getAttribute('val') ?? '');
      if (tv != null) col = applyTint(col, tv / 100000.0);
    }
    final shadeEl = el.findElements('a:shade').toList();
    if (shadeEl.isNotEmpty) {
      final sv = int.tryParse(shadeEl.first.getAttribute('val') ?? '');
      if (sv != null) col = applyTint(col, -(1.0 - sv / 100000.0));
    }
    final alphaEl = el.findElements('a:alpha').toList();
    if (alphaEl.isNotEmpty) {
      final av = int.tryParse(alphaEl.first.getAttribute('val') ?? '');
      if (av != null) {
        final a = ((av / 100000.0) * 255).round().clamp(0, 255);
        col = (a << 24) | (col & 0x00FFFFFF);
      }
    }
    return col;
  }

  /// Parses `FFRRGGBB` or `RRGGBB` or `#RRGGBB` into `0xAARRGGBB`.
  static int? parseHexColor(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim().replaceAll('#', '');
    if (cleaned.length == 6) {
      return int.tryParse('FF$cleaned', radix: 16);
    }
    if (cleaned.length == 8) {
      return int.tryParse(cleaned, radix: 16);
    }
    return null;
  }

  /// Formats ARGB int as 8-hex uppercase `FFRRGGBB` for Excel XML.
  static String toExcelArgb(int argb) =>
      (argb & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0');

  /// Formats ARGB int as 6-hex uppercase `RRGGBB` for Word/PPT XML.
  static String toRgb6(int argb) =>
      (argb & 0x00FFFFFF).toRadixString(16).toUpperCase().padLeft(6, '0');

  static const Map<String, int> _presetColors = {
    'black': 0xFF000000,
    'white': 0xFFFFFFFF,
    'red': 0xFFFF0000,
    'green': 0xFF008000,
    'blue': 0xFF0000FF,
    'yellow': 0xFFFFFF00,
    'orange': 0xFFFFA500,
    'gray': 0xFF808080,
    'grey': 0xFF808080,
    'silver': 0xFFC0C0C0,
    'navy': 0xFF000080,
    'teal': 0xFF008080,
    'purple': 0xFF800080,
    'maroon': 0xFF800000,
    'darkBlue': 0xFF00008B,
    'lightGray': 0xFFD3D3D3,
  };
}

/// Legacy Excel 64-color indexed palette (0..63).
const List<int> kExcelIndexedColors = [
  0xFF000000, 0xFFFFFFFF, 0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFFFFFF00,
  0xFFFF00FF, 0xFF00FFFF, 0xFF000000, 0xFFFFFFFF, 0xFFFF0000, 0xFF00FF00,
  0xFF0000FF, 0xFFFFFF00, 0xFFFF00FF, 0xFF00FFFF, 0xFF800000, 0xFF008000,
  0xFF000080, 0xFF808000, 0xFF800080, 0xFF008080, 0xFFC0C0C0, 0xFF808080,
  0xFF9999FF, 0xFF993366, 0xFFFFFFCC, 0xFFCCFFFF, 0xFF660066, 0xFFFF8080,
  0xFF0066CC, 0xFFCCCCFF, 0xFF000080, 0xFFFF00FF, 0xFFFFFF00, 0xFF00FFFF,
  0xFF800080, 0xFF800000, 0xFF008080, 0xFF0000FF, 0xFF00CCFF, 0xFFCCFFFF,
  0xFFCCFFCC, 0xFFFFFF99, 0xFF99CCFF, 0xFFFF99CC, 0xFFCC99FF, 0xFFFFCC99,
  0xFF3366FF, 0xFF33CCCC, 0xFF99CC00, 0xFFFFCC00, 0xFFFF9900, 0xFFFF6600,
  0xFF666699, 0xFF969696, 0xFF003366, 0xFF339966, 0xFF003300, 0xFF333300,
  0xFF993300, 0xFF993366, 0xFF333399, 0xFF333333,
];

/// Non-destructive ZIP archive vault for OpenXML packages (`.xlsx`, `.docx`, `.pptx`).
///
/// Untouched XML parts, media, VBA macros, charts, SmartArt, PivotTables,
/// animations, transitions, comments, and tracked changes are preserved
/// **byte-for-byte** untouched on save. Only parts explicitly written via
/// [writeBytes] or [writeXmlPart] are replaced.
class OoxmlVault {
  final Map<String, String> _originalNames = {}; // lower -> original casing
  final Map<String, Uint8List> _entries = {}; // lower -> raw bytes
  final Set<String> _dirty = {};
  final Set<String> _removed = {};

  OoxmlVault._();

  /// Decodes raw ZIP bytes into a non-destructive vault.
  factory OoxmlVault.fromBytes(Uint8List bytes) {
    final vault = OoxmlVault._();
    final archive = ZipDecoder().decodeBytes(bytes);
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final norm = _normPath(f.name);
      final dynamic content = f.content;
      final Uint8List raw;
      if (content is Uint8List) {
        raw = content;
      } else if (content is List<int>) {
        raw = Uint8List.fromList(content);
      } else {
        raw = Uint8List(0);
      }
      vault._originalNames[norm] = f.name.replaceAll('\\', '/');
      vault._entries[norm] = raw;
    }
    return vault;
  }

  /// Creates an empty vault for brand-new generated packages.
  factory OoxmlVault.empty() => OoxmlVault._();

  static String _normPath(String path) {
    var p = path.replaceAll('\\', '/').trim();
    while (p.startsWith('/')) {
      p = p.substring(1);
    }
    return p.toLowerCase();
  }

  static String normalizeExactPath(String path) {
    var p = path.replaceAll('\\', '/').trim();
    while (p.startsWith('/')) {
      p = p.substring(1);
    }
    final parts = <String>[];
    for (final seg in p.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(seg);
      }
    }
    return parts.join('/');
  }

  /// Resolves a relationship [target] relative to [sourcePartPath] (e.g. `ppt/slides/slide1.xml`).
  static String resolveRelPath(String sourcePartPath, String target) {
    final cleanTarget = target.replaceAll('\\', '/').trim();
    if (cleanTarget.startsWith('/')) {
      return normalizeExactPath(cleanTarget);
    }
    final src = normalizeExactPath(sourcePartPath);
    final slash = src.lastIndexOf('/');
    final dir = slash >= 0 ? src.substring(0, slash) : '';
    return normalizeExactPath(dir.isEmpty ? cleanTarget : '$dir/$cleanTarget');
  }

  /// Computes the `.rels` file path for any OOXML part (e.g. `ppt/slides/slide1.xml` -> `ppt/slides/_rels/slide1.xml.rels`).
  static String relsPathFor(String partPath) {
    final clean = normalizeExactPath(partPath);
    final slash = clean.lastIndexOf('/');
    if (slash < 0) return '_rels/$clean.rels';
    final dir = clean.substring(0, slash);
    final name = clean.substring(slash + 1);
    return '$dir/_rels/$name.rels';
  }

  static double emuToPt(num emu) => emu / 12700.0;
  static int ptToEmu(double pt) => (pt * 12700.0).round();

  bool hasPart(String path) {
    final norm = _normPath(path);
    return !_removed.contains(norm) && _entries.containsKey(norm);
  }

  String? originalCasePath(String path) => _originalNames[_normPath(path)];

  Uint8List? readBytes(String path) {
    final norm = _normPath(path);
    if (_removed.contains(norm)) return null;
    return _entries[norm];
  }

  void writeBytes(String path, Uint8List bytes) {
    final exact = normalizeExactPath(path);
    final norm = exact.toLowerCase();
    _originalNames.putIfAbsent(norm, () => exact);
    _entries[norm] = bytes;
    _removed.remove(norm);
    _dirty.add(norm);
  }

  void removePart(String path) {
    final norm = _normPath(path);
    _removed.add(norm);
    _entries.remove(norm);
    _dirty.remove(norm);
  }

  List<String> listParts({String? prefix, String? suffix}) {
    final lp = prefix?.toLowerCase();
    final ls = suffix?.toLowerCase();
    final out = <String>[];
    for (final entry in _originalNames.entries) {
      if (_removed.contains(entry.key) || !_entries.containsKey(entry.key)) {
        continue;
      }
      if (lp != null && !entry.key.startsWith(lp)) continue;
      if (ls != null && !entry.key.endsWith(ls)) continue;
      out.add(entry.value);
    }
    out.sort();
    return out;
  }

  XmlDocument? parseXmlPart(String path) {
    final bytes = readBytes(path);
    if (bytes == null || bytes.isEmpty) return null;
    try {
      return XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
    } catch (_) {
      return null;
    }
  }

  void writeXmlPart(String path, XmlDocument doc) {
    final xml = doc.toXmlString(pretty: false);
    final content = xml.startsWith('<?xml')
        ? xml
        : '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>$xml';
    writeBytes(path, Uint8List.fromList(utf8.encode(content)));
  }

  /// Finds the next free numbered part path, e.g. `ppt/media/image5.png`.
  String nextAvailablePath(String prefix, String ext) {
    int idx = 1;
    final cleanExt = ext.startsWith('.') ? ext : '.$ext';
    while (hasPart('$prefix$idx$cleanExt')) {
      idx++;
    }
    return '$prefix$idx$cleanExt';
  }

  /// Reads all relationships for a given OOXML part path.
  Map<String, OoxmlRel> parseRels(String partPath) {
    final rp = relsPathFor(partPath);
    final doc = parseXmlPart(rp);
    final map = <String, OoxmlRel>{};
    if (doc == null) return map;
    for (final el in doc.findAllElements('Relationship')) {
      final id = el.getAttribute('Id') ?? '';
      final type = el.getAttribute('Type') ?? '';
      final target = el.getAttribute('Target') ?? '';
      final mode = el.getAttribute('TargetMode') ?? '';
      if (id.isEmpty) continue;
      final external = mode.toLowerCase() == 'external';
      map[id] = OoxmlRel(
        id: id,
        type: type,
        target: target,
        resolvedPath: external ? target : resolveRelPath(partPath, target),
        isExternal: external,
      );
    }
    return map;
  }

  /// Adds a relationship entry to [partPath]'s `.rels` file and returns the new `rId`.
  String addRelationship({
    required String partPath,
    required String type,
    required String target,
    bool isExternal = false,
  }) {
    final rp = relsPathFor(partPath);
    final existingDoc = parseXmlPart(rp);
    final XmlDocument doc = existingDoc ??
        XmlDocument.parse(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"/>',
        );
    final root = doc.rootElement;
    final used = <String>{};
    for (final el in root.findElements('Relationship')) {
      final id = el.getAttribute('Id');
      if (id != null) used.add(id);
    }
    int n = 1;
    while (used.contains('rId$n')) {
      n++;
    }
    final newId = 'rId$n';
    final attrs = <XmlAttribute>[
      XmlAttribute(XmlName('Id'), newId),
      XmlAttribute(XmlName('Type'), type),
      XmlAttribute(XmlName('Target'), target),
      if (isExternal) XmlAttribute(XmlName('TargetMode'), 'External'),
    ];
    root.children.add(XmlElement(XmlName('Relationship'), attrs));
    writeXmlPart(rp, doc);
    return newId;
  }

  /// Removes a relationship by [rId] from [partPath]'s `.rels` file.
  void removeRelationship(String partPath, String rId) {
    final rp = relsPathFor(partPath);
    final doc = parseXmlPart(rp);
    if (doc == null) return;
    final toRemove = doc.rootElement
        .findElements('Relationship')
        .where((e) => e.getAttribute('Id') == rId)
        .toList();
    if (toRemove.isEmpty) return;
    for (final e in toRemove) {
      e.parent?.children.remove(e);
    }
    writeXmlPart(rp, doc);
  }

  /// Ensures an `<Default Extension="..." ContentType="..."/>` exists in `[Content_Types].xml`.
  void ensureDefaultContentType(String ext, String contentType) {
    const path = '[Content_Types].xml';
    final doc = parseXmlPart(path);
    if (doc == null) return;
    final cleanExt = ext.replaceAll('.', '').toLowerCase();
    for (final el in doc.rootElement.findElements('Default')) {
      if ((el.getAttribute('Extension') ?? '').toLowerCase() == cleanExt) {
        return;
      }
    }
    doc.rootElement.children.insert(
      0,
      XmlElement(
        XmlName('Default'),
        [
          XmlAttribute(XmlName('Extension'), cleanExt),
          XmlAttribute(XmlName('ContentType'), contentType),
        ],
      ),
    );
    writeXmlPart(path, doc);
  }

  /// Ensures an `<Override PartName="/..." ContentType="..."/>` exists in `[Content_Types].xml`.
  void ensureOverrideContentType(String partPath, String contentType) {
    const path = '[Content_Types].xml';
    final doc = parseXmlPart(path);
    if (doc == null) return;
    final targetName = '/${normalizeExactPath(partPath)}';
    for (final el in doc.rootElement.findElements('Override')) {
      if ((el.getAttribute('PartName') ?? '').toLowerCase() ==
          targetName.toLowerCase()) {
        return;
      }
    }
    doc.rootElement.children.add(
      XmlElement(
        XmlName('Override'),
        [
          XmlAttribute(XmlName('PartName'), targetName),
          XmlAttribute(XmlName('ContentType'), contentType),
        ],
      ),
    );
    writeXmlPart(path, doc);
  }

  /// Removes an `<Override>` entry from `[Content_Types].xml`.
  void removeOverrideContentType(String partPath) {
    const path = '[Content_Types].xml';
    final doc = parseXmlPart(path);
    if (doc == null) return;
    final targetName = '/${normalizeExactPath(partPath)}'.toLowerCase();
    final hits = doc.rootElement
        .findElements('Override')
        .where((e) => (e.getAttribute('PartName') ?? '').toLowerCase() == targetName)
        .toList();
    if (hits.isEmpty) return;
    for (final h in hits) {
      h.parent?.children.remove(h);
    }
    writeXmlPart(path, doc);
  }

  /// Detects advanced OOXML features that will be kept byte-safe on save.
  /// Returns human-readable feature labels (empty when file is simple/standard).
  List<String> detectComplexFeatures() {
    final found = <String>[];
    final parts = listParts().map((e) => e.toLowerCase()).toList();
    if (parts.any((p) => p.contains('vbaproject.bin'))) {
      found.add('VBA Macros');
    }
    if (parts.any((p) => p.contains('/charts/chart') && p.endsWith('.xml'))) {
      found.add('Charts');
    }
    if (parts.any((p) => p.contains('/diagrams/'))) {
      found.add('SmartArt');
    }
    if (parts.any((p) => p.contains('pivottable'))) {
      found.add('PivotTables');
    }
    if (parts.any((p) => p.contains('/embeddings/'))) {
      found.add('Embedded Objects');
    }
    if (parts.any((p) => p.contains('comments') && p.endsWith('.xml'))) {
      found.add('Comments');
    }
    if (parts.any((p) => p.contains('slicer'))) {
      found.add('Slicers');
    }
    // Check Word tracked changes & PPT animations/transitions quickly
    final docXml = readBytes('word/document.xml');
    if (docXml != null && docXml.isNotEmpty) {
      final snippet = utf8.decode(docXml, allowMalformed: true);
      if (snippet.contains('<w:ins ') || snippet.contains('<w:del ')) {
        found.add('Tracked Changes');
      }
      if (snippet.contains('footnoteReference')) {
        found.add('Footnotes');
      }
    }
    for (final sPath in listParts(prefix: 'ppt/slides/slide', suffix: '.xml')) {
      final raw = readBytes(sPath);
      if (raw == null) continue;
      final txt = utf8.decode(raw, allowMalformed: true);
      if (txt.contains('<p:timing') && !found.contains('Animations')) {
        found.add('Animations');
      }
      if (txt.contains('<p:transition') && !found.contains('Transitions')) {
        found.add('Transitions');
      }
      if (found.contains('Animations') && found.contains('Transitions')) break;
    }
    return found;
  }

  /// Serializes the archive back to bytes preserving every untouched entry verbatim.
  Uint8List encodeToBytes() {
    final out = Archive();
    final keys = _originalNames.keys.where((k) => !_removed.contains(k)).toList()
      ..sort((a, b) {
        // Put [Content_Types].xml first per OOXML best practice
        if (a == '[content_types].xml') return -1;
        if (b == '[content_types].xml') return 1;
        return a.compareTo(b);
      });
    for (final norm in keys) {
      final data = _entries[norm];
      if (data == null) continue;
      final name = _originalNames[norm] ?? norm;
      out.addFile(ArchiveFile(name, data.length, data));
    }
    final dynamic encoded = ZipEncoder().encode(out);
    if (encoded is List<int>) {
      return Uint8List.fromList(encoded);
    }
    return Uint8List(0);
  }
}
