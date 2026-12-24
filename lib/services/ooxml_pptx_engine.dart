import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'ooxml_templates.dart';
import 'ooxml_vault.dart';

/// Base element on a PowerPoint slide in logical points (`pt`).
abstract class PptxElement {
  String id;
  double xPt;
  double yPt;
  double widthPt;
  double heightPt;
  double rotationDeg;
  bool isDirty;
  bool isNew;
  String? originalXml;

  PptxElement({
    required this.id,
    required this.xPt,
    required this.yPt,
    required this.widthPt,
    required this.heightPt,
    this.rotationDeg = 0,
    this.isDirty = false,
    this.isNew = false,
    this.originalXml,
  });

  PptxElement deepCopy();
}

enum PptxShapeType { none, rect, roundRect, ellipse, triangle, arrow, line }

class PptxTextElement extends PptxElement {
  String text;
  double fontSizePt;
  String fontFamily;
  bool bold;
  bool italic;
  bool underline;
  bool bullets;
  bool rtl;
  String align; // left, center, right
  int textColor; // ARGB
  int? fillColor; // ARGB
  int? strokeColor; // ARGB
  double strokeWidthPt;
  PptxShapeType shapeType;

  PptxTextElement({
    required super.id,
    required super.xPt,
    required super.yPt,
    required super.widthPt,
    required super.heightPt,
    super.rotationDeg,
    super.isDirty,
    super.isNew,
    super.originalXml,
    required this.text,
    this.fontSizePt = 18,
    this.fontFamily = 'PlusJakartaSans',
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.bullets = false,
    this.rtl = false,
    this.align = 'left',
    this.textColor = 0xFF111827,
    this.fillColor,
    this.strokeColor,
    this.strokeWidthPt = 1.0,
    this.shapeType = PptxShapeType.none,
  });

  @override
  PptxTextElement deepCopy() => PptxTextElement(
        id: id,
        xPt: xPt,
        yPt: yPt,
        widthPt: widthPt,
        heightPt: heightPt,
        rotationDeg: rotationDeg,
        isDirty: isDirty,
        isNew: isNew,
        originalXml: originalXml,
        text: text,
        fontSizePt: fontSizePt,
        fontFamily: fontFamily,
        bold: bold,
        italic: italic,
        underline: underline,
        bullets: bullets,
        rtl: rtl,
        align: align,
        textColor: textColor,
        fillColor: fillColor,
        strokeColor: strokeColor,
        strokeWidthPt: strokeWidthPt,
        shapeType: shapeType,
      );
}

class PptxImageElement extends PptxElement {
  final Uint8List bytes;
  final String mediaPath;
  final String relId;
  final String ext;
  double cropL;
  double cropT;
  double cropR;
  double cropB;

  PptxImageElement({
    required super.id,
    required super.xPt,
    required super.yPt,
    required super.widthPt,
    required super.heightPt,
    super.rotationDeg,
    super.isDirty,
    super.isNew,
    super.originalXml,
    required this.bytes,
    required this.mediaPath,
    required this.relId,
    required this.ext,
    this.cropL = 0.0,
    this.cropT = 0.0,
    this.cropR = 0.0,
    this.cropB = 0.0,
  });

  bool get hasCrop =>
      cropL > 0.001 || cropT > 0.001 || cropR > 0.001 || cropB > 0.001;

  @override
  PptxImageElement deepCopy() => PptxImageElement(
        id: id,
        xPt: xPt,
        yPt: yPt,
        widthPt: widthPt,
        heightPt: heightPt,
        rotationDeg: rotationDeg,
        isDirty: isDirty,
        isNew: isNew,
        originalXml: originalXml,
        bytes: bytes,
        mediaPath: mediaPath,
        relId: relId,
        ext: ext,
        cropL: cropL,
        cropT: cropT,
        cropR: cropR,
        cropB: cropB,
      );
}

class PptxTableCell {
  String text;
  bool bold;
  int? bgColor;
  int textColor;

  PptxTableCell({
    required this.text,
    this.bold = false,
    this.bgColor,
    this.textColor = 0xFF111827,
  });

  PptxTableCell deepCopy() => PptxTableCell(
        text: text,
        bold: bold,
        bgColor: bgColor,
        textColor: textColor,
      );
}

class PptxTableElement extends PptxElement {
  List<List<PptxTableCell>> rows;

  PptxTableElement({
    required super.id,
    required super.xPt,
    required super.yPt,
    required super.widthPt,
    required super.heightPt,
    super.rotationDeg,
    super.isDirty,
    super.isNew,
    super.originalXml,
    required this.rows,
  });

  @override
  PptxTableElement deepCopy() => PptxTableElement(
        id: id,
        xPt: xPt,
        yPt: yPt,
        widthPt: widthPt,
        heightPt: heightPt,
        rotationDeg: rotationDeg,
        isDirty: isDirty,
        isNew: isNew,
        originalXml: originalXml,
        rows: rows.map((r) => r.map((c) => c.deepCopy()).toList()).toList(),
      );
}

class PptxUnknownElement extends PptxElement {
  final String label;

  PptxUnknownElement({
    required super.id,
    required super.xPt,
    required super.yPt,
    required super.widthPt,
    required super.heightPt,
    required this.label,
    required String rawXml,
  }) : super(originalXml: rawXml);

  @override
  PptxUnknownElement deepCopy() => PptxUnknownElement(
        id: id,
        xPt: xPt,
        yPt: yPt,
        widthPt: widthPt,
        heightPt: heightPt,
        label: label,
        rawXml: originalXml ?? '',
      );
}

class PptxSlideModel {
  String xmlPath;
  String relId;
  String sldId;
  int bgColor; // ARGB
  int? bgGradientEnd; // ARGB if gradient
  Uint8List? bgImageBytes;
  List<PptxElement> elements;
  String notes;
  String? notesPath;
  bool isDirty;
  bool isNew;
  bool bgDirty;
  bool notesDirty;

  PptxSlideModel({
    required this.xmlPath,
    required this.relId,
    required this.sldId,
    this.bgColor = 0xFFFFFFFF,
    this.bgGradientEnd,
    this.bgImageBytes,
    required this.elements,
    this.notes = '',
    this.notesPath,
    this.isDirty = false,
    this.isNew = false,
    this.bgDirty = false,
    this.notesDirty = false,
  });

  PptxSlideModel deepCopy() => PptxSlideModel(
        xmlPath: xmlPath,
        relId: relId,
        sldId: sldId,
        bgColor: bgColor,
        bgGradientEnd: bgGradientEnd,
        bgImageBytes: bgImageBytes,
        elements: elements.map((e) => e.deepCopy()).toList(),
        notes: notes,
        notesPath: notesPath,
        isDirty: isDirty,
        isNew: isNew,
        bgDirty: bgDirty,
        notesDirty: notesDirty,
      );

  String get summaryTitle {
    for (final e in elements) {
      if (e is PptxTextElement && e.text.trim().isNotEmpty) {
        return e.text.trim().split('\n').first;
      }
    }
    return 'Slide';
  }
}

/// Non-destructive, zero-damage PowerPoint (.pptx) deck engine.
class OoxmlPptxDeck {
  final OoxmlVault vault;
  final OoxmlThemePalette theme;
  final List<String> complexFeatures;
  double slideWidthPt;
  double slideHeightPt;
  List<PptxSlideModel> slides;
  bool orderDirty;

  OoxmlPptxDeck({
    required this.vault,
    required this.theme,
    required this.complexFeatures,
    this.slideWidthPt = 720,
    this.slideHeightPt = 405,
    required this.slides,
    this.orderDirty = false,
  });

  double get aspectRatio =>
      (slideHeightPt > 0 ? slideWidthPt / slideHeightPt : 16 / 9).clamp(1.0, 2.2);

  factory OoxmlPptxDeck.parsePptx(Uint8List bytes) {
    final vault = OoxmlVault.fromBytes(bytes);
    final theme = OoxmlThemePalette.fromXml(vault.parseXmlPart('ppt/theme/theme1.xml'));
    final complex = vault.detectComplexFeatures();

    double widthPt = 720;
    double heightPt = 405;
    final presDoc = vault.parseXmlPart('ppt/presentation.xml');
    final presRels = vault.parseRels('ppt/presentation.xml');
    final slides = <PptxSlideModel>[];

    if (presDoc != null) {
      final szList = presDoc.findAllElements('p:sldSz').toList();
      if (szList.isNotEmpty) {
        final cx = double.tryParse(szList.first.getAttribute('cx') ?? '');
        final cy = double.tryParse(szList.first.getAttribute('cy') ?? '');
        if (cx != null && cx > 0) widthPt = OoxmlVault.emuToPt(cx);
        if (cy != null && cy > 0) heightPt = OoxmlVault.emuToPt(cy);
      }
      int fallback = 1;
      for (final sid in presDoc.findAllElements('p:sldId')) {
        final rId = sid.getAttribute('r:id') ?? '';
        final idAttr = sid.getAttribute('id') ?? '${255 + fallback}';
        String slidePath = '';
        if (rId.isNotEmpty && presRels.containsKey(rId)) {
          slidePath = presRels[rId]!.resolvedPath;
        }
        if (slidePath.isEmpty || !vault.hasPart(slidePath)) {
          slidePath = 'ppt/slides/slide$fallback.xml';
        }
        slides.add(_parseSlide(vault, slidePath, rId, idAttr, theme, widthPt, heightPt));
        fallback++;
      }
    }

    if (slides.isEmpty) {
      final discovered = vault.listParts(prefix: 'ppt/slides/slide', suffix: '.xml');
      for (int i = 0; i < discovered.length; i++) {
        slides.add(_parseSlide(vault, discovered[i], 'rId${i + 1}', '${256 + i}', theme, widthPt, heightPt));
      }
    }

    if (slides.isEmpty) {
      return OoxmlPptxDeck.blank();
    }

    return OoxmlPptxDeck(
      vault: vault,
      theme: theme,
      complexFeatures: complex,
      slideWidthPt: widthPt,
      slideHeightPt: heightPt,
      slides: slides,
    );
  }

  factory OoxmlPptxDeck.blank() {
    final bytes = OoxmlTemplates.buildPptx(
      slides: const [
        (
          title: 'Title Slide',
          body: 'Add your subtitle here',
          bgHex: 'FFFFFF',
          accentHex: 'C2410C',
          fgHex: '111827',
        ),
      ],
    );
    return OoxmlPptxDeck.parsePptx(bytes);
  }

  static PptxSlideModel _parseSlide(
    OoxmlVault vault,
    String slidePath,
    String relId,
    String sldId,
    OoxmlThemePalette theme,
    double slideW,
    double slideH,
  ) {
    final doc = vault.parseXmlPart(slidePath);
    final rels = vault.parseRels(slidePath);

    // Notes discovery
    String notes = '';
    String? notesPath;
    for (final r in rels.values) {
      if (r.type.toLowerCase().contains('notesslide')) {
        notesPath = r.resolvedPath;
        final nd = vault.parseXmlPart(notesPath);
        if (nd != null) {
          notes = nd.findAllElements('a:t').map((e) => e.innerText).join('\n').trim();
        }
        break;
      }
    }

    int bgColor = 0xFFFFFFFF;
    int? bgGradientEnd;
    Uint8List? bgImage;
    final elements = <PptxElement>[];

    if (doc != null) {
      // Background resolution: slide -> layout -> master
      final bgInfo = _parseBgFromXml(doc, vault, rels, theme);
      if (bgInfo != null) {
        bgColor = bgInfo.color ?? bgColor;
        bgGradientEnd = bgInfo.gradEnd;
        bgImage = bgInfo.image;
      } else {
        for (final r in rels.values) {
          if (r.type.toLowerCase().contains('slidelayout')) {
            final lDoc = vault.parseXmlPart(r.resolvedPath);
            if (lDoc != null) {
              final lRels = vault.parseRels(r.resolvedPath);
              final lBg = _parseBgFromXml(lDoc, vault, lRels, theme);
              if (lBg != null) {
                bgColor = lBg.color ?? bgColor;
                bgGradientEnd = lBg.gradEnd;
                bgImage = lBg.image;
                break;
              }
            }
          }
        }
      }

      // Parse slide shapes / pictures / tables inside p:spTree
      final spTreeList = doc.findAllElements('p:spTree').toList();
      if (spTreeList.isNotEmpty) {
        int nextId = 1;
        for (final node in spTreeList.first.childElements) {
          final local = node.name.local;
          if (local == 'sp') {
            final parsed = _parseShape(node, theme, slideW, slideH, 'el_${nextId++}');
            if (parsed != null) elements.add(parsed);
          } else if (local == 'pic') {
            final parsed = _parsePic(node, vault, rels, 'el_${nextId++}');
            if (parsed != null) elements.add(parsed);
          } else if (local == 'graphicFrame') {
            final tblList = node.findAllElements('a:tbl').toList();
            if (tblList.isNotEmpty) {
              elements.add(_parseGraphicTable(node, tblList.first, theme, 'el_${nextId++}'));
            } else {
              final xf = _readXfrm(node);
              elements.add(PptxUnknownElement(
                id: 'el_${nextId++}',
                xPt: xf.x,
                yPt: xf.y,
                widthPt: xf.w > 0 ? xf.w : 240,
                heightPt: xf.h > 0 ? xf.h : 120,
                label: 'Chart / SmartArt',
                rawXml: node.toXmlString(pretty: false),
              ));
            }
          } else if (local == 'grpSp') {
            final xf = _readXfrm(node);
            elements.add(PptxUnknownElement(
              id: 'el_${nextId++}',
              xPt: xf.x,
              yPt: xf.y,
              widthPt: xf.w > 0 ? xf.w : 200,
              heightPt: xf.h > 0 ? xf.h : 120,
              label: 'Grouped Shapes',
              rawXml: node.toXmlString(pretty: false),
            ));
          }
        }
      }
    }

    return PptxSlideModel(
      xmlPath: slidePath,
      relId: relId,
      sldId: sldId,
      bgColor: bgColor,
      bgGradientEnd: bgGradientEnd,
      bgImageBytes: bgImage,
      elements: elements,
      notes: notes,
      notesPath: notesPath,
    );
  }

  static ({int? color, int? gradEnd, Uint8List? image})? _parseBgFromXml(
    XmlDocument doc,
    OoxmlVault vault,
    Map<String, OoxmlRel> rels,
    OoxmlThemePalette theme,
  ) {
    final bgs = doc.findAllElements('p:bgPr').toList();
    if (bgs.isEmpty) return null;
    final bgPr = bgs.first;
    final solid = bgPr.getElement('a:solidFill');
    if (solid != null) {
      final clr = theme.resolveDrawingColor(solid);
      if (clr != null) return (color: clr, gradEnd: null, image: null);
    }
    final grad = bgPr.getElement('a:gradFill');
    if (grad != null) {
      final stops = grad.findAllElements('a:gs').toList();
      if (stops.isNotEmpty) {
        final c1 = theme.resolveDrawingColor(stops.first);
        final c2 = stops.length > 1 ? theme.resolveDrawingColor(stops.last) : null;
        if (c1 != null) return (color: c1, gradEnd: c2, image: null);
      }
    }
    final blip = bgPr.findAllElements('a:blip').toList();
    if (blip.isNotEmpty) {
      final embed = blip.first.getAttribute('r:embed') ?? '';
      if (embed.isNotEmpty && rels.containsKey(embed)) {
        final bytes = vault.readBytes(rels[embed]!.resolvedPath);
        if (bytes != null && bytes.isNotEmpty) {
          return (color: null, gradEnd: null, image: bytes);
        }
      }
    }
    return null;
  }

  static ({double x, double y, double w, double h, double rot}) _readXfrm(XmlElement el) {
    final xfrmList = el.findAllElements('a:xfrm').toList();
    if (xfrmList.isEmpty) return (x: 40, y: 40, w: 300, h: 80, rot: 0);
    final xfrm = xfrmList.first;
    final off = xfrm.getElement('a:off');
    final ext = xfrm.getElement('a:ext');
    final rotRaw = double.tryParse(xfrm.getAttribute('rot') ?? '') ?? 0;
    return (
      x: OoxmlVault.emuToPt(double.tryParse(off?.getAttribute('x') ?? '') ?? 0),
      y: OoxmlVault.emuToPt(double.tryParse(off?.getAttribute('y') ?? '') ?? 0),
      w: OoxmlVault.emuToPt(double.tryParse(ext?.getAttribute('cx') ?? '') ?? 0),
      h: OoxmlVault.emuToPt(double.tryParse(ext?.getAttribute('cy') ?? '') ?? 0),
      rot: rotRaw / 60000.0,
    );
  }

  static PptxTextElement? _parseShape(
    XmlElement sp,
    OoxmlThemePalette theme,
    double slideW,
    double slideH,
    String fallbackId,
  ) {
    final cNvPr = sp.findAllElements('p:cNvPr').toList();
    final id = cNvPr.isNotEmpty ? (cNvPr.first.getAttribute('id') ?? fallbackId) : fallbackId;
    final xf = _readXfrm(sp);

    // Geometry type
    final prstList = sp.findAllElements('a:prstGeom').toList();
    final prst = prstList.isNotEmpty ? (prstList.first.getAttribute('prst') ?? '') : '';
    PptxShapeType shapeType = PptxShapeType.none;
    switch (prst) {
      case 'rect':
        shapeType = PptxShapeType.rect;
        break;
      case 'roundRect':
        shapeType = PptxShapeType.roundRect;
        break;
      case 'ellipse':
        shapeType = PptxShapeType.ellipse;
        break;
      case 'triangle':
        shapeType = PptxShapeType.triangle;
        break;
      case 'rightArrow':
        shapeType = PptxShapeType.arrow;
        break;
      case 'line':
        shapeType = PptxShapeType.line;
        break;
    }

    // Fill & stroke from p:spPr
    int? fillColor;
    int? strokeColor;
    double strokeW = 1.0;
    final spPr = sp.getElement('p:spPr');
    if (spPr != null) {
      final solid = spPr.getElement('a:solidFill');
      if (solid != null) fillColor = theme.resolveDrawingColor(solid);
      final ln = spPr.getElement('a:ln');
      if (ln != null) {
        final lnSolid = ln.getElement('a:solidFill');
        if (lnSolid != null) strokeColor = theme.resolveDrawingColor(lnSolid);
        final wEmu = double.tryParse(ln.getAttribute('w') ?? '');
        if (wEmu != null && wEmu > 0) strokeW = OoxmlVault.emuToPt(wEmu).clamp(0.5, 8.0);
      }
    }

    // Text body parsing
    final txBody = sp.getElement('p:txBody');
    final lines = <String>[];
    double fontSizePt = 18;
    bool bold = false;
    bool italic = false;
    bool underline = false;
    bool bullets = false;
    bool rtl = false;
    String align = 'left';
    int textColor = theme.colors['dk1'] ?? 0xFF111827;
    String fontFamily = 'PlusJakartaSans';

    if (txBody != null) {
      for (final p in txBody.findElements('a:p')) {
        final pPr = p.getElement('a:pPr');
        if (pPr != null) {
          final algn = pPr.getAttribute('algn') ?? '';
          if (algn == 'ctr') align = 'center';
          if (algn == 'r') align = 'right';
          if (pPr.getAttribute('rtl') == '1') rtl = true;
          if (pPr.getElement('a:buChar') != null || pPr.getElement('a:buAutoNum') != null) {
            bullets = true;
          }
        }
        final t = p.findAllElements('a:t').map((e) => e.innerText).join();
        lines.add(t);
        for (final rPr in p.findAllElements('a:rPr')) {
          final sz = double.tryParse(rPr.getAttribute('sz') ?? '');
          if (sz != null && sz > 0) fontSizePt = (sz / 100.0).clamp(8.0, 96.0);
          if (rPr.getAttribute('b') == '1') bold = true;
          if (rPr.getAttribute('i') == '1') italic = true;
          final u = rPr.getAttribute('u');
          if (u != null && u != 'none') underline = true;
          final clr = theme.resolveDrawingColor(rPr.getElement('a:solidFill'));
          if (clr != null) textColor = clr;
          final latin = rPr.getElement('a:latin')?.getAttribute('typeface');
          if (latin != null && latin.isNotEmpty) fontFamily = latin;
        }
      }
    }

    final text = lines.join('\n').trimRight();
    if (text.isEmpty && fillColor == null && strokeColor == null) {
      return null;
    }

    return PptxTextElement(
      id: id,
      xPt: xf.x,
      yPt: xf.y,
      widthPt: xf.w > 0 ? xf.w : (slideW * 0.7),
      heightPt: xf.h > 0 ? xf.h : 60,
      rotationDeg: xf.rot,
      originalXml: sp.toXmlString(pretty: false),
      text: text,
      fontSizePt: fontSizePt,
      fontFamily: fontFamily,
      bold: bold,
      italic: italic,
      underline: underline,
      bullets: bullets,
      rtl: rtl,
      align: align,
      textColor: textColor,
      fillColor: fillColor,
      strokeColor: strokeColor,
      strokeWidthPt: strokeW,
      shapeType: text.isEmpty && shapeType == PptxShapeType.none
          ? PptxShapeType.rect
          : shapeType,
    );
  }

  static PptxImageElement? _parsePic(
    XmlElement pic,
    OoxmlVault vault,
    Map<String, OoxmlRel> rels,
    String fallbackId,
  ) {
    final blip = pic.findAllElements('a:blip').toList();
    if (blip.isEmpty) return null;
    final embed = blip.first.getAttribute('r:embed') ?? '';
    if (embed.isEmpty || !rels.containsKey(embed)) return null;
    final path = rels[embed]!.resolvedPath;
    final bytes = vault.readBytes(path);
    if (bytes == null || bytes.isEmpty) return null;
    final xf = _readXfrm(pic);
    final cNvPr = pic.findAllElements('p:cNvPr').toList();
    final id = cNvPr.isNotEmpty ? (cNvPr.first.getAttribute('id') ?? fallbackId) : fallbackId;
    final ext = path.contains('.') ? path.split('.').last.toLowerCase() : 'png';

    double cropL = 0.0;
    double cropT = 0.0;
    double cropR = 0.0;
    double cropB = 0.0;
    final srcRectList = pic.findAllElements('a:srcRect').toList();
    if (srcRectList.isNotEmpty) {
      final sr = srcRectList.first;
      cropL = ((double.tryParse(sr.getAttribute('l') ?? '') ?? 0) / 100000.0)
          .clamp(0.0, 0.9);
      cropT = ((double.tryParse(sr.getAttribute('t') ?? '') ?? 0) / 100000.0)
          .clamp(0.0, 0.9);
      cropR = ((double.tryParse(sr.getAttribute('r') ?? '') ?? 0) / 100000.0)
          .clamp(0.0, 0.9);
      cropB = ((double.tryParse(sr.getAttribute('b') ?? '') ?? 0) / 100000.0)
          .clamp(0.0, 0.9);
    }

    return PptxImageElement(
      id: id,
      xPt: xf.x,
      yPt: xf.y,
      widthPt: xf.w > 0 ? xf.w : 220,
      heightPt: xf.h > 0 ? xf.h : 150,
      rotationDeg: xf.rot,
      originalXml: pic.toXmlString(pretty: false),
      bytes: bytes,
      mediaPath: path,
      relId: embed,
      ext: ext,
      cropL: cropL,
      cropT: cropT,
      cropR: cropR,
      cropB: cropB,
    );
  }

  static PptxTableElement _parseGraphicTable(
    XmlElement frame,
    XmlElement tbl,
    OoxmlThemePalette theme,
    String fallbackId,
  ) {
    final xf = _readXfrm(frame);
    final rows = <List<PptxTableCell>>[];
    for (final tr in tbl.findElements('a:tr')) {
      final cells = <PptxTableCell>[];
      for (final tc in tr.findElements('a:tc')) {
        final t = tc.findAllElements('a:t').map((e) => e.innerText).join(' ');
        final tcPr = tc.getElement('a:tcPr');
        final bg = theme.resolveDrawingColor(tcPr?.getElement('a:solidFill'));
        cells.add(PptxTableCell(text: t, bgColor: bg, bold: rows.isEmpty));
      }
      if (cells.isNotEmpty) rows.add(cells);
    }
    return PptxTableElement(
      id: fallbackId,
      xPt: xf.x,
      yPt: xf.y,
      widthPt: xf.w > 0 ? xf.w : 440,
      heightPt: xf.h > 0 ? xf.h : 180,
      rotationDeg: xf.rot,
      originalXml: frame.toXmlString(pretty: false),
      rows: rows.isEmpty ? [[PptxTableCell(text: '')]] : rows,
    );
  }

  PptxSlideModel addBlankSlide({int? bgColor}) {
    final n = _nextSlideNum();
    final path = 'ppt/slides/slide$n.xml';
    final relId = vault.addRelationship(
      partPath: 'ppt/presentation.xml',
      type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide',
      target: 'slides/slide$n.xml',
    );
    vault.ensureOverrideContentType(
      path,
      'application/vnd.openxmlformats-officedocument.presentationml.slide+xml',
    );
    final slide = PptxSlideModel(
      xmlPath: path,
      relId: relId,
      sldId: '${256 + n + slides.length}',
      bgColor: bgColor ?? 0xFFFFFFFF,
      elements: [
        PptxTextElement(
          id: '10',
          xPt: 48,
          yPt: 36,
          widthPt: slideWidthPt - 96,
          heightPt: 60,
          text: 'Slide Title',
          fontSizePt: 28,
          bold: true,
          textColor: 0xFF111827,
          isDirty: true,
          isNew: true,
        ),
        PptxTextElement(
          id: '11',
          xPt: 48,
          yPt: 112,
          widthPt: slideWidthPt - 96,
          heightPt: slideHeightPt - 156,
          text: 'Tap to add content',
          fontSizePt: 18,
          bullets: true,
          textColor: 0xFF334155,
          isDirty: true,
          isNew: true,
        ),
      ],
      isDirty: true,
      isNew: true,
      bgDirty: true,
    );
    slides.add(slide);
    orderDirty = true;
    return slide;
  }

  PptxSlideModel duplicateSlide(int index) {
    final src = slides[index];
    final copy = src.deepCopy();
    final n = _nextSlideNum();
    copy.xmlPath = 'ppt/slides/slide$n.xml';
    copy.relId = vault.addRelationship(
      partPath: 'ppt/presentation.xml',
      type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide',
      target: 'slides/slide$n.xml',
    );
    copy.sldId = '${260 + n + slides.length}';
    copy.isDirty = true;
    copy.isNew = true;
    copy.bgDirty = true;
    vault.ensureOverrideContentType(
      copy.xmlPath,
      'application/vnd.openxmlformats-officedocument.presentationml.slide+xml',
    );
    slides.insert(index + 1, copy);
    orderDirty = true;
    return copy;
  }

  PptxImageElement addImageToSlide(
    PptxSlideModel slide,
    Uint8List imgBytes, {
    String ext = 'png',
    double widthPt = 240,
    double heightPt = 160,
  }) {
    final cleanExt = ext.replaceAll('.', '').toLowerCase();
    final safeExt = (cleanExt == 'jpg' || cleanExt == 'jpeg' || cleanExt == 'png' || cleanExt == 'webp')
        ? cleanExt
        : 'png';
    final mediaPath = vault.nextAvailablePath('ppt/media/image', safeExt);
    vault.writeBytes(mediaPath, imgBytes);
    final fileName = mediaPath.split('/').last;
    final relId = vault.addRelationship(
      partPath: slide.xmlPath,
      type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/image',
      target: '../media/$fileName',
    );
    final mime = safeExt == 'png'
        ? 'image/png'
        : (safeExt == 'webp' ? 'image/webp' : 'image/jpeg');
    vault.ensureDefaultContentType(safeExt, mime);
    final el = PptxImageElement(
      id: '${DateTime.now().millisecondsSinceEpoch % 100000}',
      xPt: (slideWidthPt - widthPt) / 2,
      yPt: (slideHeightPt - heightPt) / 2,
      widthPt: widthPt,
      heightPt: heightPt,
      bytes: imgBytes,
      mediaPath: mediaPath,
      relId: relId,
      ext: safeExt,
      isDirty: true,
      isNew: true,
    );
    slide.elements.add(el);
    slide.isDirty = true;
    return el;
  }

  int _nextSlideNum() {
    int n = slides.length + 1;
    while (vault.hasPart('ppt/slides/slide$n.xml')) {
      n++;
    }
    return n;
  }

  /// Surgical, non-destructive save to `.pptx` bytes.
  Uint8List saveToBytes() {
    for (final slide in slides) {
      if (slide.notesDirty) {
        _writeNotes(slide);
        slide.notesDirty = false;
      }
      if (!slide.isDirty && !slide.isNew && !slide.bgDirty && !slide.elements.any((e) => e.isDirty || e.isNew)) {
        continue;
      }
      vault.writeXmlPart(slide.xmlPath, _buildSlideDocument(slide));
      slide.isDirty = false;
      slide.isNew = false;
      slide.bgDirty = false;
      for (final el in slide.elements) {
        el.isDirty = false;
        el.isNew = false;
      }
    }

    if (orderDirty) {
      final presDoc = vault.parseXmlPart('ppt/presentation.xml');
      if (presDoc != null) {
        final sldIdLst = presDoc.findAllElements('p:sldIdLst').toList();
        if (sldIdLst.isNotEmpty) {
          sldIdLst.first.children.clear();
          for (final s in slides) {
            sldIdLst.first.children.add(XmlElement(XmlName('p:sldId'), [
              XmlAttribute(XmlName('id'), s.sldId),
              XmlAttribute(XmlName('r:id'), s.relId),
            ]));
          }
          vault.writeXmlPart('ppt/presentation.xml', presDoc);
        }
      }
      orderDirty = false;
    }

    return vault.encodeToBytes();
  }

  void _writeNotes(PptxSlideModel slide) {
    final path = slide.notesPath ?? vault.nextAvailablePath('ppt/notesSlides/notesSlide', 'xml');
    final esc = slide.notes.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    final xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:notes xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
        '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr><a:xfrm/></p:grpSpPr>'
        '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Notes"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
        '<p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>'
        '<a:p><a:r><a:rPr lang="en-US"/><a:t>$esc</a:t></a:r></a:p>'
        '</p:txBody></p:sp></p:spTree></p:cSld></p:notes>';
    vault.writeBytes(path, Uint8List.fromList(utf8.encode(xml)));
    if (slide.notesPath == null) {
      slide.notesPath = path;
      final fileName = path.split('/').last;
      vault.addRelationship(
        partPath: slide.xmlPath,
        type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/notesSlide',
        target: '../notesSlides/$fileName',
      );
      vault.ensureOverrideContentType(
        path,
        'application/vnd.openxmlformats-officedocument.presentationml.notesSlide+xml',
      );
    }
  }

  XmlDocument _buildSlideDocument(PptxSlideModel slide) {
    final bgHex = OoxmlThemePalette.toRgb6(slide.bgColor);
    final spTreeChildren = <String>[
      '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>',
      '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>',
    ];

    for (final el in slide.elements) {
      if (!el.isDirty && !el.isNew && el.originalXml != null && el.originalXml!.isNotEmpty) {
        spTreeChildren.add(el.originalXml!);
        continue;
      }
      if (el is PptxTextElement) {
        spTreeChildren.add(_buildShapeXml(el));
      } else if (el is PptxImageElement) {
        spTreeChildren.add(_buildPicXml(el));
      } else if (el is PptxTableElement) {
        spTreeChildren.add(_buildTableXml(el));
      } else if (el is PptxUnknownElement && el.originalXml != null) {
        spTreeChildren.add(el.originalXml!);
      }
    }

    final raw = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
        '<p:cSld>'
        '<p:bg><p:bgPr><a:solidFill><a:srgbClr val="$bgHex"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>'
        '<p:spTree>${spTreeChildren.join()}</p:spTree>'
        '</p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>';
    return XmlDocument.parse(raw);
  }

  String _esc(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

  String _buildShapeXml(PptxTextElement el) {
    final x = OoxmlVault.ptToEmu(el.xPt);
    final y = OoxmlVault.ptToEmu(el.yPt);
    final cx = OoxmlVault.ptToEmu(el.widthPt);
    final cy = OoxmlVault.ptToEmu(el.heightPt);
    final rot = (el.rotationDeg * 60000).round();
    final prst = switch (el.shapeType) {
      PptxShapeType.roundRect => 'roundRect',
      PptxShapeType.ellipse => 'ellipse',
      PptxShapeType.triangle => 'triangle',
      PptxShapeType.arrow => 'rightArrow',
      PptxShapeType.line => 'line',
      _ => 'rect',
    };
    final fillXml = el.fillColor != null
        ? '<a:solidFill><a:srgbClr val="${OoxmlThemePalette.toRgb6(el.fillColor!)}"/></a:solidFill>'
        : '<a:noFill/>';
    final lnXml = el.strokeColor != null
        ? '<a:ln w="${OoxmlVault.ptToEmu(el.strokeWidthPt)}"><a:solidFill><a:srgbClr val="${OoxmlThemePalette.toRgb6(el.strokeColor!)}"/></a:solidFill></a:ln>'
        : '';
    final algn = el.align == 'center' ? 'ctr' : (el.align == 'right' ? 'r' : 'l');
    final szHundredths = (el.fontSizePt * 100).round();
    final clr = OoxmlThemePalette.toRgb6(el.textColor);
    final paras = el.text.split('\n').map((line) {
      final bu = el.bullets ? '<a:buChar char="•"/>' : '';
      return '<a:p><a:pPr algn="$algn"${el.rtl ? ' rtl="1"' : ''}>$bu</a:pPr>'
          '<a:r><a:rPr lang="en-US" sz="$szHundredths" b="${el.bold ? 1 : 0}" i="${el.italic ? 1 : 0}"${el.underline ? ' u="sng"' : ''}>'
          '<a:solidFill><a:srgbClr val="$clr"/></a:solidFill>'
          '<a:latin typeface="${_esc(el.fontFamily)}"/></a:rPr>'
          '<a:t>${_esc(line)}</a:t></a:r></a:p>';
    }).join();

    return '<p:sp><p:nvSpPr><p:cNvPr id="${el.id}" name="Shape ${el.id}"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
        '<p:spPr><a:xfrm rot="$rot"><a:off x="$x" y="$y"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="$prst"><a:avLst/></a:prstGeom>$fillXml$lnXml</p:spPr>'
        '<p:txBody><a:bodyPr wrap="square"/><a:lstStyle/>$paras</p:txBody></p:sp>';
  }

  String _buildPicXml(PptxImageElement el) {
    final x = OoxmlVault.ptToEmu(el.xPt);
    final y = OoxmlVault.ptToEmu(el.yPt);
    final cx = OoxmlVault.ptToEmu(el.widthPt);
    final cy = OoxmlVault.ptToEmu(el.heightPt);
    final rot = (el.rotationDeg * 60000).round();
    final srcRectXml = el.hasCrop
        ? '<a:srcRect l="${(el.cropL * 100000).round()}" t="${(el.cropT * 100000).round()}" r="${(el.cropR * 100000).round()}" b="${(el.cropB * 100000).round()}"/>'
        : '';
    return '<p:pic><p:nvPicPr><p:cNvPr id="${el.id}" name="Image ${el.id}"/><p:cNvPicPr/><p:nvPr/></p:nvPicPr>'
        '<p:blipFill><a:blip r:embed="${el.relId}"/>$srcRectXml<a:stretch><a:fillRect/></a:stretch></p:blipFill>'
        '<p:spPr><a:xfrm rot="$rot"><a:off x="$x" y="$y"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>';
  }

  String _buildTableXml(PptxTableElement el) {
    final x = OoxmlVault.ptToEmu(el.xPt);
    final y = OoxmlVault.ptToEmu(el.yPt);
    final cx = OoxmlVault.ptToEmu(el.widthPt);
    final cy = OoxmlVault.ptToEmu(el.heightPt);
    final cols = el.rows.isNotEmpty ? el.rows.first.length : 1;
    final colW = (cx / cols).round();
    final rowH = (cy / (el.rows.isNotEmpty ? el.rows.length : 1)).round();
    final grid = List.filled(cols, '<a:gridCol w="$colW"/>').join();
    final rowsXml = el.rows.map((r) {
      final cells = r.map((c) {
        final fill = c.bgColor != null
            ? '<a:tcPr><a:solidFill><a:srgbClr val="${OoxmlThemePalette.toRgb6(c.bgColor!)}"/></a:solidFill></a:tcPr>'
            : '<a:tcPr/>';
        return '<a:tc><a:txBody><a:bodyPr/><a:lstStyle/>'
            '<a:p><a:r><a:rPr sz="1400" b="${c.bold ? 1 : 0}">'
            '<a:solidFill><a:srgbClr val="${OoxmlThemePalette.toRgb6(c.textColor)}"/></a:solidFill></a:rPr>'
            '<a:t>${_esc(c.text)}</a:t></a:r></a:p></a:txBody>$fill</a:tc>';
      }).join();
      return '<a:tr h="$rowH">$cells</a:tr>';
    }).join();
    return '<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="${el.id}" name="Table ${el.id}"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>'
        '<p:xfrm><a:off x="$x" y="$y"/><a:ext cx="$cx" cy="$cy"/></p:xfrm>'
        '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table">'
        '<a:tbl><a:tblPr/><a:tblGrid>$grid</a:tblGrid>$rowsXml</a:tbl>'
        '</a:graphicData></a:graphic></p:graphicFrame>';
  }
}
