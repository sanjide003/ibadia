import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'ooxml_templates.dart';
import 'ooxml_vault.dart';

/// Run of formatted text inside a Word paragraph.
class DocxRun {
  String text;
  bool bold;
  bool italic;
  bool underline;
  bool strike;
  int? color; // ARGB
  int? highlight; // ARGB
  String? fontFamily;
  double? fontSize; // pt

  DocxRun({
    required this.text,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.color,
    this.highlight,
    this.fontFamily,
    this.fontSize,
  });

  DocxRun deepCopy() => DocxRun(
        text: text,
        bold: bold,
        italic: italic,
        underline: underline,
        strike: strike,
        color: color,
        highlight: highlight,
        fontFamily: fontFamily,
        fontSize: fontSize,
      );
}

enum DocxListKind { none, bullet, number }

/// Base type for document body blocks.
abstract class DocxBlock {
  bool isDirty;
  bool isNew;
  String? originalXml; // preserved verbatim if untouched

  DocxBlock({
    this.isDirty = false,
    this.isNew = false,
    this.originalXml,
  });

  DocxBlock deepCopy();
}

class DocxParagraphBlock extends DocxBlock {
  List<DocxRun> runs;
  String styleId; // Normal, Title, Heading1, Heading2, Heading3, Quote
  String align; // left, center, right, justify
  bool rtl;
  double lineSpacing; // multiplier (1.0, 1.15, 1.5, 2.0)
  double spaceAfterPt;
  DocxListKind listKind;
  int listLevel;

  DocxParagraphBlock({
    required this.runs,
    this.styleId = 'Normal',
    this.align = 'left',
    this.rtl = false,
    this.lineSpacing = 1.25,
    this.spaceAfterPt = 6.0,
    this.listKind = DocxListKind.none,
    this.listLevel = 0,
    super.isDirty,
    super.isNew,
    super.originalXml,
  });

  String get plainText => runs.map((r) => r.text).join();

  set plainText(String value) {
    if (runs.isEmpty) {
      runs.add(DocxRun(text: value));
    } else if (runs.length == 1) {
      runs[0].text = value;
    } else {
      final first = runs.first.deepCopy()..text = value;
      runs = [first];
    }
    isDirty = true;
  }

  DocxRun get primaryRun {
    if (runs.isEmpty) return DocxRun(text: '');
    return runs.first;
  }

  int get headingLevel {
    final s = styleId.toLowerCase();
    if (s == 'title') return 0;
    if (s.contains('heading1') || s == 'h1' || s == 'heading 1') return 1;
    if (s.contains('heading2') || s == 'h2' || s == 'heading 2') return 2;
    if (s.contains('heading3') || s == 'h3' || s == 'heading 3') return 3;
    return -1;
  }

  @override
  DocxParagraphBlock deepCopy() => DocxParagraphBlock(
        runs: runs.map((r) => r.deepCopy()).toList(),
        styleId: styleId,
        align: align,
        rtl: rtl,
        lineSpacing: lineSpacing,
        spaceAfterPt: spaceAfterPt,
        listKind: listKind,
        listLevel: listLevel,
        isDirty: isDirty,
        isNew: isNew,
        originalXml: originalXml,
      );
}

class DocxTableCell {
  String text;
  bool bold;
  int? shadingColor; // ARGB
  int? textColor; // ARGB
  String align;

  DocxTableCell({
    required this.text,
    this.bold = false,
    this.shadingColor,
    this.textColor,
    this.align = 'left',
  });

  DocxTableCell deepCopy() => DocxTableCell(
        text: text,
        bold: bold,
        shadingColor: shadingColor,
        textColor: textColor,
        align: align,
      );
}

class DocxTableBlock extends DocxBlock {
  List<List<DocxTableCell>> rows;
  int? borderColor;

  DocxTableBlock({
    required this.rows,
    this.borderColor = 0xFFCBD5E1,
    super.isDirty,
    super.isNew,
    super.originalXml,
  });

  int get colCount =>
      rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);

  @override
  DocxTableBlock deepCopy() => DocxTableBlock(
        rows: rows.map((r) => r.map((c) => c.deepCopy()).toList()).toList(),
        borderColor: borderColor,
        isDirty: isDirty,
        isNew: isNew,
        originalXml: originalXml,
      );
}

class DocxImageBlock extends DocxBlock {
  final Uint8List bytes;
  final String mediaPath;
  final String relId;
  final String ext;
  double widthPt;
  double heightPt;

  DocxImageBlock({
    required this.bytes,
    required this.mediaPath,
    required this.relId,
    required this.ext,
    this.widthPt = 320,
    this.heightPt = 200,
    super.isDirty,
    super.isNew,
    super.originalXml,
  });

  @override
  DocxImageBlock deepCopy() => DocxImageBlock(
        bytes: bytes,
        mediaPath: mediaPath,
        relId: relId,
        ext: ext,
        widthPt: widthPt,
        heightPt: heightPt,
        isDirty: isDirty,
        isNew: isNew,
        originalXml: originalXml,
      );
}

class DocxPageBreakBlock extends DocxBlock {
  DocxPageBreakBlock({
    super.isDirty,
    super.isNew,
    super.originalXml,
  });

  @override
  DocxPageBreakBlock deepCopy() => DocxPageBreakBlock(
        isDirty: isDirty,
        isNew: isNew,
        originalXml: originalXml,
      );
}

/// Any complex OOXML block (SmartArt, drawing canvas, chart, sdt, etc.)
/// preserved verbatim untouched on save.
class DocxUnknownBlock extends DocxBlock {
  final String label;

  DocxUnknownBlock({
    required this.label,
    required String rawXml,
  }) : super(originalXml: rawXml);

  @override
  DocxUnknownBlock deepCopy() => DocxUnknownBlock(
        label: label,
        rawXml: originalXml ?? '',
      );
}

class DocxPageSetup {
  double widthPt;
  double heightPt;
  double marginTopPt;
  double marginRightPt;
  double marginBottomPt;
  double marginLeftPt;
  bool landscape;
  bool dirty;

  DocxPageSetup({
    this.widthPt = 595.3, // A4
    this.heightPt = 841.9,
    this.marginTopPt = 54,
    this.marginRightPt = 54,
    this.marginBottomPt = 54,
    this.marginLeftPt = 54,
    this.landscape = false,
    this.dirty = false,
  });

  DocxPageSetup deepCopy() => DocxPageSetup(
        widthPt: widthPt,
        heightPt: heightPt,
        marginTopPt: marginTopPt,
        marginRightPt: marginRightPt,
        marginBottomPt: marginBottomPt,
        marginLeftPt: marginLeftPt,
        landscape: landscape,
        dirty: dirty,
      );
}

/// Non-destructive, zero-damage DOCX / plain-text document engine.
class OoxmlDocxDocument {
  final OoxmlVault vault;
  final bool isDocx;
  final OoxmlThemePalette theme;
  final List<String> complexFeatures;
  List<DocxBlock> blocks;
  DocxPageSetup pageSetup;
  String headerText;
  String footerText;
  bool headerDirty;
  bool footerDirty;
  bool bodyOrderDirty;
  String? _headerPath;
  String? _footerPath;
  String? _sectPrXml;

  OoxmlDocxDocument({
    required this.vault,
    required this.isDocx,
    required this.theme,
    required this.complexFeatures,
    required this.blocks,
    required this.pageSetup,
    this.headerText = '',
    this.footerText = '',
    this.headerDirty = false,
    this.footerDirty = false,
    this.bodyOrderDirty = false,
    String? headerPath,
    String? footerPath,
    String? sectPrXml,
  })  : _headerPath = headerPath,
        _footerPath = footerPath,
        _sectPrXml = sectPrXml;

  int get wordCount {
    int count = 0;
    for (final b in blocks) {
      if (b is DocxParagraphBlock) {
        final t = b.plainText.trim();
        if (t.isNotEmpty) count += t.split(RegExp(r'\s+')).length;
      } else if (b is DocxTableBlock) {
        for (final row in b.rows) {
          for (final cell in row) {
            final t = cell.text.trim();
            if (t.isNotEmpty) count += t.split(RegExp(r'\s+')).length;
          }
        }
      }
    }
    return count;
  }

  int get charCount {
    int count = 0;
    for (final b in blocks) {
      if (b is DocxParagraphBlock) {
        count += b.plainText.length;
      } else if (b is DocxTableBlock) {
        for (final row in b.rows) {
          for (final cell in row) {
            count += cell.text.length;
          }
        }
      }
    }
    return count;
  }

  List<DocxBlock> snapshotBlocks() => blocks.map((b) => b.deepCopy()).toList();

  /// Parses an `.docx` package non-destructively.
  factory OoxmlDocxDocument.parseDocx(Uint8List bytes) {
    final vault = OoxmlVault.fromBytes(bytes);
    final theme = OoxmlThemePalette.fromXml(vault.parseXmlPart('word/theme/theme1.xml'));
    final complex = vault.detectComplexFeatures();
    final rels = vault.parseRels('word/document.xml');
    final numKindMap = _parseNumberingKinds(vault);

    // Header / Footer discovery
    String? headerPath;
    String? footerPath;
    String headerText = '';
    String footerText = '';
    for (final r in rels.values) {
      if (headerPath == null && r.type.toLowerCase().contains('/header')) {
        headerPath = r.resolvedPath;
        headerText = _extractPlainText(vault.parseXmlPart(headerPath));
      }
      if (footerPath == null && r.type.toLowerCase().contains('/footer')) {
        footerPath = r.resolvedPath;
        footerText = _extractPlainText(vault.parseXmlPart(footerPath));
      }
    }

    final docXml = vault.parseXmlPart('word/document.xml');
    final blocks = <DocxBlock>[];
    final pageSetup = DocxPageSetup();
    String? sectPrXml;

    if (docXml != null) {
      final bodyList = docXml.findAllElements('w:body').toList();
      final body = bodyList.isNotEmpty
          ? bodyList.first
          : docXml.rootElement.childElements.firstWhere(
              (e) => e.name.local == 'body',
              orElse: () => docXml.rootElement,
            );

      for (final node in body.childElements) {
        final local = node.name.local;
        if (local == 'sectPr') {
          sectPrXml = node.toXmlString(pretty: false);
          _parseSectPr(node, pageSetup);
        } else if (local == 'p') {
          blocks.addAll(_parseParagraphNode(node, vault, rels, numKindMap));
        } else if (local == 'tbl') {
          blocks.add(_parseTableNode(node));
        } else {
          blocks.add(DocxUnknownBlock(
            label: _labelForUnknown(local),
            rawXml: node.toXmlString(pretty: false),
          ));
        }
      }
    }

    if (blocks.isEmpty) {
      blocks.add(DocxParagraphBlock(runs: [DocxRun(text: '')], isNew: true));
    }

    return OoxmlDocxDocument(
      vault: vault,
      isDocx: true,
      theme: theme,
      complexFeatures: complex,
      blocks: blocks,
      pageSetup: pageSetup,
      headerText: headerText,
      footerText: footerText,
      headerPath: headerPath,
      footerPath: footerPath,
      sectPrXml: sectPrXml,
    );
  }

  /// Parses plain text / Markdown files into structured paragraphs.
  factory OoxmlDocxDocument.parsePlainText(Uint8List bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final blocks = <DocxBlock>[];
    for (final line in lines) {
      if (line.startsWith('# ')) {
        blocks.add(DocxParagraphBlock(
          runs: [DocxRun(text: line.substring(2), bold: true, fontSize: 18)],
          styleId: 'Heading1',
          spaceAfterPt: 8,
        ));
      } else if (line.startsWith('## ')) {
        blocks.add(DocxParagraphBlock(
          runs: [DocxRun(text: line.substring(3), bold: true, fontSize: 15)],
          styleId: 'Heading2',
          spaceAfterPt: 6,
        ));
      } else if (line.startsWith('- ') || line.startsWith('• ')) {
        blocks.add(DocxParagraphBlock(
          runs: [DocxRun(text: line.substring(2))],
          listKind: DocxListKind.bullet,
        ));
      } else {
        blocks.add(DocxParagraphBlock(runs: [DocxRun(text: line)]));
      }
    }
    if (blocks.isEmpty) {
      blocks.add(DocxParagraphBlock(runs: [DocxRun(text: '')]));
    }
    return OoxmlDocxDocument(
      vault: OoxmlVault.empty(),
      isDocx: false,
      theme: OoxmlThemePalette.fallback,
      complexFeatures: const [],
      blocks: blocks,
      pageSetup: DocxPageSetup(),
    );
  }

  factory OoxmlDocxDocument.blank() {
    final bytes = OoxmlTemplates.buildDocx(
      title: '',
      paragraphs: const [''],
    );
    return OoxmlDocxDocument.parseDocx(bytes);
  }

  static String _labelForUnknown(String local) {
    switch (local) {
      case 'sdt':
        return 'Structured Content / TOC';
      case 'bookmarkStart':
      case 'bookmarkEnd':
        return 'Bookmark';
      default:
        return 'Preserved Block ($local)';
    }
  }

  static String _extractPlainText(XmlDocument? doc) {
    if (doc == null) return '';
    return doc.findAllElements('w:t').map((e) => e.innerText).join(' ').trim();
  }

  static Map<String, DocxListKind> _parseNumberingKinds(OoxmlVault vault) {
    final doc = vault.parseXmlPart('word/numbering.xml');
    if (doc == null) return const {};
    final abstractKind = <String, DocxListKind>{};
    for (final ab in doc.findAllElements('w:abstractNum')) {
      final aid = ab.getAttribute('w:abstractNumId') ?? '';
      final fmts = ab.findAllElements('w:numFmt').toList();
      final val = fmts.isNotEmpty ? (fmts.first.getAttribute('w:val') ?? '').toLowerCase() : '';
      abstractKind[aid] = val == 'bullet' ? DocxListKind.bullet : DocxListKind.number;
    }
    final out = <String, DocxListKind>{};
    for (final n in doc.findAllElements('w:num')) {
      final nid = n.getAttribute('w:numId') ?? '';
      final abRef = n.findElements('w:abstractNumId').toList();
      final aid = abRef.isNotEmpty ? (abRef.first.getAttribute('w:val') ?? '') : '';
      if (nid.isNotEmpty && abstractKind.containsKey(aid)) {
        out[nid] = abstractKind[aid]!;
      }
    }
    return out;
  }

  static void _parseSectPr(XmlElement sectPr, DocxPageSetup out) {
    final pgSz = sectPr.getElement('w:pgSz');
    if (pgSz != null) {
      final w = double.tryParse(pgSz.getAttribute('w:w') ?? '');
      final h = double.tryParse(pgSz.getAttribute('w:h') ?? '');
      if (w != null && w > 0) out.widthPt = w / 20.0;
      if (h != null && h > 0) out.heightPt = h / 20.0;
      out.landscape = (pgSz.getAttribute('w:orient') ?? '').toLowerCase() == 'landscape' ||
          out.widthPt > out.heightPt;
    }
    final pgMar = sectPr.getElement('w:pgMar');
    if (pgMar != null) {
      double? readTwips(String attr) {
        final v = double.tryParse(pgMar.getAttribute(attr) ?? '');
        return v != null ? v / 20.0 : null;
      }

      out.marginTopPt = readTwips('w:top') ?? out.marginTopPt;
      out.marginRightPt = readTwips('w:right') ?? out.marginRightPt;
      out.marginBottomPt = readTwips('w:bottom') ?? out.marginBottomPt;
      out.marginLeftPt = readTwips('w:left') ?? out.marginLeftPt;
    }
  }

  static List<DocxBlock> _parseParagraphNode(
    XmlElement p,
    OoxmlVault vault,
    Map<String, OoxmlRel> rels,
    Map<String, DocxListKind> numKindMap,
  ) {
    // Check explicit page break inside paragraph
    final hasPageBreak = p.findAllElements('w:br').any(
          (br) => (br.getAttribute('w:type') ?? '').toLowerCase() == 'page',
        );

    final rawXml = p.toXmlString(pretty: false);
    final pPr = p.getElement('w:pPr');
    String styleId = 'Normal';
    String align = 'left';
    bool rtl = false;
    double lineSpacing = 1.25;
    double spaceAfterPt = 6.0;
    DocxListKind listKind = DocxListKind.none;
    int listLevel = 0;

    if (pPr != null) {
      final pStyle = pPr.getElement('w:pStyle');
      if (pStyle != null) styleId = pStyle.getAttribute('w:val') ?? 'Normal';
      final jc = pPr.getElement('w:jc');
      if (jc != null) {
        final v = (jc.getAttribute('w:val') ?? 'left').toLowerCase();
        if (v == 'both' || v == 'distribute') {
          align = 'justify';
        } else if (v == 'center' || v == 'right' || v == 'left') {
          align = v;
        }
      }
      rtl = pPr.getElement('w:bidi') != null;
      final spacing = pPr.getElement('w:spacing');
      if (spacing != null) {
        final after = double.tryParse(spacing.getAttribute('w:after') ?? '');
        if (after != null) spaceAfterPt = (after / 20.0).clamp(0.0, 48.0);
        final line = double.tryParse(spacing.getAttribute('w:line') ?? '');
        if (line != null && line > 0) lineSpacing = (line / 240.0).clamp(1.0, 2.5);
      }
      final numPr = pPr.getElement('w:numPr');
      if (numPr != null) {
        final nid = numPr.getElement('w:numId')?.getAttribute('w:val') ?? '';
        listLevel = int.tryParse(numPr.getElement('w:ilvl')?.getAttribute('w:val') ?? '') ?? 0;
        listKind = numKindMap[nid] ?? DocxListKind.bullet;
      }
    }

    // Check embedded images inside this paragraph
    final imageBlocks = <DocxImageBlock>[];
    for (final blip in p.findAllElements('a:blip')) {
      final embed = blip.getAttribute('r:embed') ?? '';
      if (embed.isNotEmpty && rels.containsKey(embed)) {
        final path = rels[embed]!.resolvedPath;
        final imgBytes = vault.readBytes(path);
        if (imgBytes != null && imgBytes.isNotEmpty) {
          final ext = path.contains('.') ? path.split('.').last.toLowerCase() : 'png';
          double wPt = 320;
          double hPt = 200;
          final extents = p.findAllElements('wp:extent').toList();
          if (extents.isNotEmpty) {
            final cx = double.tryParse(extents.first.getAttribute('cx') ?? '');
            final cy = double.tryParse(extents.first.getAttribute('cy') ?? '');
            if (cx != null && cx > 0) wPt = OoxmlVault.emuToPt(cx).clamp(40.0, 520.0);
            if (cy != null && cy > 0) hPt = OoxmlVault.emuToPt(cy).clamp(30.0, 520.0);
          }
          imageBlocks.add(DocxImageBlock(
            bytes: imgBytes,
            mediaPath: path,
            relId: embed,
            ext: ext,
            widthPt: wPt,
            heightPt: hPt,
            originalXml: rawXml,
          ));
        }
      }
    }

    final runs = <DocxRun>[];
    for (final r in p.findElements('w:r')) {
      final text = r.findAllElements('w:t').map((e) => e.innerText).join();
      final hasTab = r.findElements('w:tab').isNotEmpty;
      final content = hasTab ? '\t$text' : text;
      if (content.isEmpty) continue;
      final rPr = r.getElement('w:rPr');
      bool bold = false;
      bool italic = false;
      bool underline = false;
      bool strike = false;
      int? color;
      int? highlight;
      String? fontFamily;
      double? fontSize;
      if (rPr != null) {
        bold = rPr.getElement('w:b') != null && rPr.getElement('w:b')!.getAttribute('w:val') != '0';
        italic = rPr.getElement('w:i') != null && rPr.getElement('w:i')!.getAttribute('w:val') != '0';
        underline = rPr.getElement('w:u') != null && rPr.getElement('w:u')!.getAttribute('w:val') != 'none';
        strike = rPr.getElement('w:strike') != null;
        final clr = rPr.getElement('w:color')?.getAttribute('w:val');
        if (clr != null && clr != 'auto') color = OoxmlThemePalette.parseHexColor(clr);
        final hl = rPr.getElement('w:highlight')?.getAttribute('w:val');
        if (hl != null) highlight = _wordHighlightToArgb(hl);
        final shd = rPr.getElement('w:shd')?.getAttribute('w:fill');
        if (highlight == null && shd != null && shd != 'auto') {
          highlight = OoxmlThemePalette.parseHexColor(shd);
        }
        fontFamily = rPr.getElement('w:rFonts')?.getAttribute('w:ascii') ??
            rPr.getElement('w:rFonts')?.getAttribute('w:hAnsi');
        final sz = double.tryParse(rPr.getElement('w:sz')?.getAttribute('w:val') ?? '');
        if (sz != null && sz > 0) fontSize = sz / 2.0;
      }
      runs.add(DocxRun(
        text: content,
        bold: bold,
        italic: italic,
        underline: underline,
        strike: strike,
        color: color,
        highlight: highlight,
        fontFamily: fontFamily,
        fontSize: fontSize,
      ));
    }

    final result = <DocxBlock>[];
    if (imageBlocks.isNotEmpty) {
      result.addAll(imageBlocks);
      if (runs.isEmpty) return result;
    }

    if (runs.isEmpty && hasPageBreak) {
      result.add(DocxPageBreakBlock(originalXml: rawXml));
      return result;
    }

    result.add(DocxParagraphBlock(
      runs: runs.isEmpty ? [DocxRun(text: '')] : runs,
      styleId: styleId,
      align: align,
      rtl: rtl,
      lineSpacing: lineSpacing,
      spaceAfterPt: spaceAfterPt,
      listKind: listKind,
      listLevel: listLevel,
      originalXml: imageBlocks.isEmpty ? rawXml : null,
    ));

    if (hasPageBreak) {
      result.add(DocxPageBreakBlock(isNew: false));
    }
    return result;
  }

  static int? _wordHighlightToArgb(String name) {
    switch (name.toLowerCase()) {
      case 'yellow':
        return 0xFFFEF08A;
      case 'green':
        return 0xFFBBF7D0;
      case 'cyan':
        return 0xFFA5F3FC;
      case 'magenta':
        return 0xFFF5D0FE;
      case 'blue':
        return 0xFFBFDBFE;
      case 'red':
        return 0xFFFECACA;
      case 'lightgray':
      case 'lightgrey':
        return 0xFFE5E7EB;
      default:
        return null;
    }
  }

  static DocxTableBlock _parseTableNode(XmlElement tbl) {
    final rows = <List<DocxTableCell>>[];
    for (final tr in tbl.findElements('w:tr')) {
      final cells = <DocxTableCell>[];
      for (final tc in tr.findElements('w:tc')) {
        final tcPr = tc.getElement('w:tcPr');
        final shdFill = tcPr?.getElement('w:shd')?.getAttribute('w:fill');
        final shading = (shdFill != null && shdFill != 'auto' && shdFill != 'FFFFFF')
            ? OoxmlThemePalette.parseHexColor(shdFill)
            : null;
        final textParts = <String>[];
        bool bold = false;
        int? textColor;
        String align = 'left';
        for (final p in tc.findElements('w:p')) {
          final jc = p.getElement('w:pPr')?.getElement('w:jc')?.getAttribute('w:val');
          if (jc == 'center' || jc == 'right' || jc == 'left') align = jc!;
          final t = p.findAllElements('w:t').map((e) => e.innerText).join();
          if (t.isNotEmpty) textParts.add(t);
          for (final rPr in p.findAllElements('w:rPr')) {
            if (rPr.getElement('w:b') != null) bold = true;
            final clr = rPr.getElement('w:color')?.getAttribute('w:val');
            if (textColor == null && clr != null && clr != 'auto') {
              textColor = OoxmlThemePalette.parseHexColor(clr);
            }
          }
        }
        cells.add(DocxTableCell(
          text: textParts.join('\n'),
          bold: bold,
          shadingColor: shading,
          textColor: textColor,
          align: align,
        ));
      }
      if (cells.isNotEmpty) rows.add(cells);
    }
    return DocxTableBlock(
      rows: rows.isEmpty ? [[DocxTableCell(text: '')]] : rows,
      originalXml: tbl.toXmlString(pretty: false),
    );
  }

  /// Registers a newly inserted image cleanly into `word/media/*`, `.rels`, and `[Content_Types].xml`.
  DocxImageBlock addImage(Uint8List imgBytes, {String ext = 'png', double widthPt = 300, double heightPt = 190}) {
    final cleanExt = ext.replaceAll('.', '').toLowerCase();
    final safeExt = (cleanExt == 'jpg' || cleanExt == 'jpeg' || cleanExt == 'png' || cleanExt == 'webp')
        ? cleanExt
        : 'png';
    String mediaPath = '';
    String relId = '';
    if (isDocx) {
      mediaPath = vault.nextAvailablePath('word/media/image', safeExt);
      vault.writeBytes(mediaPath, imgBytes);
      final target = mediaPath.replaceFirst('word/', '');
      relId = vault.addRelationship(
        partPath: 'word/document.xml',
        type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/image',
        target: target,
      );
      final mime = safeExt == 'png'
          ? 'image/png'
          : (safeExt == 'webp' ? 'image/webp' : 'image/jpeg');
      vault.ensureDefaultContentType(safeExt, mime);
    }
    bodyOrderDirty = true;
    return DocxImageBlock(
      bytes: imgBytes,
      mediaPath: mediaPath,
      relId: relId,
      ext: safeExt,
      widthPt: widthPt,
      heightPt: heightPt,
      isDirty: true,
      isNew: true,
    );
  }

  /// Surgical, non-destructive save to `.docx` or plain text bytes.
  Uint8List saveToBytes() {
    if (!isDocx) {
      final out = <String>[];
      for (final b in blocks) {
        if (b is DocxParagraphBlock) {
          if (b.headingLevel == 1) {
            out.add('# ${b.plainText}');
          } else if (b.headingLevel == 2) {
            out.add('## ${b.plainText}');
          } else if (b.listKind == DocxListKind.bullet) {
            out.add('- ${b.plainText}');
          } else {
            out.add(b.plainText);
          }
        } else if (b is DocxTableBlock) {
          for (final r in b.rows) {
            out.add(r.map((c) => c.text).join(' | '));
          }
        }
      }
      return Uint8List.fromList(utf8.encode(out.join('\n')));
    }

    // Ensure header/footer edits patch cleanly
    if (headerDirty && _headerPath != null) {
      _writeSimpleHeaderFooter(_headerPath!, 'w:hdr', headerText);
      headerDirty = false;
    } else if (headerDirty && headerText.trim().isNotEmpty) {
      const hp = 'word/header1.xml';
      _headerPath = hp;
      _writeSimpleHeaderFooter(hp, 'w:hdr', headerText);
      vault.ensureOverrideContentType(
        hp,
        'application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml',
      );
      vault.addRelationship(
        partPath: 'word/document.xml',
        type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/header',
        target: 'header1.xml',
      );
      headerDirty = false;
    }

    if (footerDirty && _footerPath != null) {
      _writeSimpleHeaderFooter(_footerPath!, 'w:ftr', footerText);
      footerDirty = false;
    } else if (footerDirty && footerText.trim().isNotEmpty) {
      const fp = 'word/footer1.xml';
      _footerPath = fp;
      _writeSimpleHeaderFooter(fp, 'w:ftr', footerText);
      vault.ensureOverrideContentType(
        fp,
        'application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml',
      );
      vault.addRelationship(
        partPath: 'word/document.xml',
        type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer',
        target: 'footer1.xml',
      );
      footerDirty = false;
    }

    final anyDirty = bodyOrderDirty ||
        pageSetup.dirty ||
        blocks.any((b) => b.isDirty || b.isNew);
    if (!anyDirty) {
      return vault.encodeToBytes();
    }

    final docXml = vault.parseXmlPart('word/document.xml');
    if (docXml == null) return vault.encodeToBytes();

    final bodyList = docXml.findAllElements('w:body').toList();
    final body = bodyList.isNotEmpty
        ? bodyList.first
        : docXml.rootElement.childElements.firstWhere(
            (e) => e.name.local == 'body',
            orElse: () => docXml.rootElement,
          );

    body.children.clear();
    for (int i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (!b.isDirty && !b.isNew && b.originalXml != null && b.originalXml!.isNotEmpty) {
        try {
          final parsed = XmlDocument.parse(b.originalXml!).rootElement.copy();
          body.children.add(parsed);
          continue;
        } catch (_) {
          // Fall through to clean regeneration for this block only.
        }
      }
      if (b is DocxParagraphBlock) {
        body.children.add(_buildParagraphXml(b));
      } else if (b is DocxTableBlock) {
        body.children.add(_buildTableXml(b));
      } else if (b is DocxImageBlock) {
        body.children.add(_buildImageXml(b, i + 1));
      } else if (b is DocxPageBreakBlock) {
        body.children.add(_buildPageBreakXml());
      } else if (b is DocxUnknownBlock && b.originalXml != null) {
        try {
          body.children.add(XmlDocument.parse(b.originalXml!).rootElement.copy());
        } catch (_) {}
      }
      b.isDirty = false;
      b.isNew = false;
    }

    body.children.add(_buildSectPrXml());
    bodyOrderDirty = false;
    pageSetup.dirty = false;
    vault.writeXmlPart('word/document.xml', docXml);
    return vault.encodeToBytes();
  }

  void _writeSimpleHeaderFooter(String path, String rootTag, String text) {
    final esc = text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    final xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<$rootTag xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:p><w:pPr><w:jc w:val="center"/></w:pPr>'
        '<w:r><w:rPr><w:color w:val="6B7280"/><w:sz w:val="18"/></w:rPr>'
        '<w:t xml:space="preserve">$esc</w:t></w:r></w:p></$rootTag>';
    vault.writeBytes(path, Uint8List.fromList(utf8.encode(xml)));
  }

  XmlElement _buildParagraphXml(DocxParagraphBlock b) {
    final pPrChildren = <XmlNode>[];
    if (b.styleId.isNotEmpty && b.styleId != 'Normal') {
      pPrChildren.add(XmlElement(XmlName('w:pStyle'), [XmlAttribute(XmlName('w:val'), b.styleId)]));
    }
    if (b.align != 'left') {
      final jcVal = b.align == 'justify' ? 'both' : b.align;
      pPrChildren.add(XmlElement(XmlName('w:jc'), [XmlAttribute(XmlName('w:val'), jcVal)]));
    }
    if (b.rtl) {
      pPrChildren.add(XmlElement(XmlName('w:bidi')));
    }
    pPrChildren.add(XmlElement(XmlName('w:spacing'), [
      XmlAttribute(XmlName('w:after'), '${(b.spaceAfterPt * 20).round()}'),
      XmlAttribute(XmlName('w:line'), '${(b.lineSpacing * 240).round()}'),
      XmlAttribute(XmlName('w:lineRule'), 'auto'),
    ]));
    if (b.listKind != DocxListKind.none) {
      // Visual bullet/number marker if numbering.xml isn't configured for new lists
      pPrChildren.add(XmlElement(XmlName('w:ind'), [
        XmlAttribute(XmlName('w:left'), '${(360 + b.listLevel * 320)}'),
      ]));
    }

    final pChildren = <XmlNode>[XmlElement(XmlName('w:pPr'), [], pPrChildren)];
    if (b.listKind == DocxListKind.bullet) {
      pChildren.add(XmlElement(XmlName('w:r'), [], [
        XmlElement(XmlName('w:t'), [XmlAttribute(XmlName('xml:space'), 'preserve')], [XmlText('• ')]),
      ]));
    }
    for (final run in b.runs) {
      final rPrChildren = <XmlNode>[
        if (run.fontFamily != null && run.fontFamily!.isNotEmpty)
          XmlElement(XmlName('w:rFonts'), [
            XmlAttribute(XmlName('w:ascii'), run.fontFamily!),
            XmlAttribute(XmlName('w:hAnsi'), run.fontFamily!),
          ]),
        if (run.bold) XmlElement(XmlName('w:b')),
        if (run.italic) XmlElement(XmlName('w:i')),
        if (run.underline) XmlElement(XmlName('w:u'), [XmlAttribute(XmlName('w:val'), 'single')]),
        if (run.strike) XmlElement(XmlName('w:strike')),
        if (run.color != null)
          XmlElement(XmlName('w:color'), [XmlAttribute(XmlName('w:val'), OoxmlThemePalette.toRgb6(run.color!))]),
        if (run.highlight != null)
          XmlElement(XmlName('w:shd'), [
            XmlAttribute(XmlName('w:val'), 'clear'),
            XmlAttribute(XmlName('w:fill'), OoxmlThemePalette.toRgb6(run.highlight!)),
          ]),
        if (run.fontSize != null)
          XmlElement(XmlName('w:sz'), [XmlAttribute(XmlName('w:val'), '${(run.fontSize! * 2).round()}')]),
      ];
      pChildren.add(XmlElement(XmlName('w:r'), [], [
        if (rPrChildren.isNotEmpty) XmlElement(XmlName('w:rPr'), [], rPrChildren),
        XmlElement(XmlName('w:t'), [XmlAttribute(XmlName('xml:space'), 'preserve')], [XmlText(run.text)]),
      ]));
    }
    return XmlElement(XmlName('w:p'), [], pChildren);
  }

  XmlElement _buildTableXml(DocxTableBlock b) {
    final borderHex = OoxmlThemePalette.toRgb6(b.borderColor ?? 0xFFCBD5E1);
    final tblPr = XmlElement(XmlName('w:tblPr'), [], [
      XmlElement(XmlName('w:tblW'), [
        XmlAttribute(XmlName('w:w'), '5000'),
        XmlAttribute(XmlName('w:type'), 'pct'),
      ]),
      XmlElement(XmlName('w:tblBorders'), [], [
        for (final edge in const ['top', 'left', 'bottom', 'right', 'insideH', 'insideV'])
          XmlElement(XmlName('w:$edge'), [
            XmlAttribute(XmlName('w:val'), 'single'),
            XmlAttribute(XmlName('w:sz'), '4'),
            XmlAttribute(XmlName('w:color'), borderHex),
          ]),
      ]),
    ]);
    final trNodes = <XmlNode>[tblPr];
    for (final row in b.rows) {
      final tcNodes = <XmlNode>[];
      for (final cell in row) {
        final tcPr = XmlElement(XmlName('w:tcPr'), [], [
          if (cell.shadingColor != null)
            XmlElement(XmlName('w:shd'), [
              XmlAttribute(XmlName('w:val'), 'clear'),
              XmlAttribute(XmlName('w:fill'), OoxmlThemePalette.toRgb6(cell.shadingColor!)),
            ]),
        ]);
        final rPr = XmlElement(XmlName('w:rPr'), [], [
          if (cell.bold) XmlElement(XmlName('w:b')),
          if (cell.textColor != null)
            XmlElement(XmlName('w:color'), [XmlAttribute(XmlName('w:val'), OoxmlThemePalette.toRgb6(cell.textColor!))]),
        ]);
        tcNodes.add(XmlElement(XmlName('w:tc'), [], [
          tcPr,
          XmlElement(XmlName('w:p'), [], [
            XmlElement(XmlName('w:pPr'), [], [
              XmlElement(XmlName('w:jc'), [XmlAttribute(XmlName('w:val'), cell.align)]),
            ]),
            XmlElement(XmlName('w:r'), [], [
              rPr,
              XmlElement(XmlName('w:t'), [XmlAttribute(XmlName('xml:space'), 'preserve')], [XmlText(cell.text)]),
            ]),
          ]),
        ]));
      }
      trNodes.add(XmlElement(XmlName('w:tr'), [], tcNodes));
    }
    return XmlElement(XmlName('w:tbl'), [], trNodes);
  }

  XmlElement _buildImageXml(DocxImageBlock b, int idNum) {
    final cx = OoxmlVault.ptToEmu(b.widthPt);
    final cy = OoxmlVault.ptToEmu(b.heightPt);
    final xml = '<w:p xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
        'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<w:pPr><w:jc w:val="center"/></w:pPr>'
        '<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/>'
        '<wp:docPr id="$idNum" name="Image $idNum"/>'
        '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic><pic:nvPicPr><pic:cNvPr id="$idNum" name="image$idNum.${b.ext}"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="${b.relId}"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
        '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';
    return XmlDocument.parse(xml).rootElement.copy();
  }

  XmlElement _buildPageBreakXml() {
    return XmlElement(XmlName('w:p'), [], [
      XmlElement(XmlName('w:r'), [], [
        XmlElement(XmlName('w:br'), [XmlAttribute(XmlName('w:type'), 'page')]),
      ]),
    ]);
  }

  XmlElement _buildSectPrXml() {
    if (!pageSetup.dirty && _sectPrXml != null && _sectPrXml!.isNotEmpty) {
      try {
        return XmlDocument.parse(_sectPrXml!).rootElement.copy();
      } catch (_) {}
    }
    return XmlElement(XmlName('w:sectPr'), [], [
      XmlElement(XmlName('w:pgSz'), [
        XmlAttribute(XmlName('w:w'), '${(pageSetup.widthPt * 20).round()}'),
        XmlAttribute(XmlName('w:h'), '${(pageSetup.heightPt * 20).round()}'),
        if (pageSetup.landscape) XmlAttribute(XmlName('w:orient'), 'landscape'),
      ]),
      XmlElement(XmlName('w:pgMar'), [
        XmlAttribute(XmlName('w:top'), '${(pageSetup.marginTopPt * 20).round()}'),
        XmlAttribute(XmlName('w:right'), '${(pageSetup.marginRightPt * 20).round()}'),
        XmlAttribute(XmlName('w:bottom'), '${(pageSetup.marginBottomPt * 20).round()}'),
        XmlAttribute(XmlName('w:left'), '${(pageSetup.marginLeftPt * 20).round()}'),
        XmlAttribute(XmlName('w:header'), '708'),
        XmlAttribute(XmlName('w:footer'), '708'),
        XmlAttribute(XmlName('w:gutter'), '0'),
      ]),
    ]);
  }
}
