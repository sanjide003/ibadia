import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:xml/xml.dart';

import 'ooxml_templates.dart';
import 'ooxml_vault.dart';
import 'spreadsheet_formula_engine.dart';

/// Parsed merged cell range (0-indexed inclusive).
class XlsxMergeRange {
  final int startRow;
  final int startCol;
  final int endRow;
  final int endCol;

  const XlsxMergeRange({
    required this.startRow,
    required this.startCol,
    required this.endRow,
    required this.endCol,
  });

  bool contains(int r, int c) =>
      r >= startRow && r <= endRow && c >= startCol && c <= endCol;

  bool isAnchor(int r, int c) => r == startRow && c == startCol;

  String toRef() =>
      '${SpreadsheetFormulaEngine.colLabel(startCol)}${startRow + 1}:'
      '${SpreadsheetFormulaEngine.colLabel(endCol)}${endRow + 1}';

  static XlsxMergeRange? parse(String ref) {
    final parts = ref.split(':');
    if (parts.length != 2) return null;
    final a = SpreadsheetFormulaEngine.parseCellRef(parts[0]);
    final b = SpreadsheetFormulaEngine.parseCellRef(parts[1]);
    if (a == null || b == null) return null;
    return XlsxMergeRange(
      startRow: math.min(a.$1, b.$1),
      startCol: math.min(a.$2, b.$2),
      endRow: math.max(a.$1, b.$1),
      endCol: math.max(a.$2, b.$2),
    );
  }
}

/// Complete resolved style for a single spreadsheet cell.
class XlsxCellStyle {
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final double fontSize;
  final String? fontFamily;
  final int? textColor; // ARGB
  final int? bgColor; // ARGB
  final bool borderTop;
  final bool borderRight;
  final bool borderBottom;
  final bool borderLeft;
  final int? borderColor; // ARGB
  final String hAlign; // '', 'left', 'center', 'right'
  final String vAlign; // '', 'top', 'center', 'bottom'
  final bool wrapText;
  final String numFmtCode;

  const XlsxCellStyle({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.fontSize = 11.0,
    this.fontFamily,
    this.textColor,
    this.bgColor,
    this.borderTop = false,
    this.borderRight = false,
    this.borderBottom = false,
    this.borderLeft = false,
    this.borderColor,
    this.hAlign = '',
    this.vAlign = 'center',
    this.wrapText = false,
    this.numFmtCode = 'General',
  });

  bool get hasAnyBorder => borderTop || borderRight || borderBottom || borderLeft;

  XlsxCellStyle copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    double? fontSize,
    String? fontFamily,
    int? textColor,
    bool clearTextColor = false,
    int? bgColor,
    bool clearBgColor = false,
    bool? borderTop,
    bool? borderRight,
    bool? borderBottom,
    bool? borderLeft,
    int? borderColor,
    String? hAlign,
    String? vAlign,
    bool? wrapText,
    String? numFmtCode,
  }) {
    return XlsxCellStyle(
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strike: strike ?? this.strike,
      fontSize: fontSize ?? this.fontSize,
      fontFamily: fontFamily ?? this.fontFamily,
      textColor: clearTextColor ? null : (textColor ?? this.textColor),
      bgColor: clearBgColor ? null : (bgColor ?? this.bgColor),
      borderTop: borderTop ?? this.borderTop,
      borderRight: borderRight ?? this.borderRight,
      borderBottom: borderBottom ?? this.borderBottom,
      borderLeft: borderLeft ?? this.borderLeft,
      borderColor: borderColor ?? this.borderColor,
      hAlign: hAlign ?? this.hAlign,
      vAlign: vAlign ?? this.vAlign,
      wrapText: wrapText ?? this.wrapText,
      numFmtCode: numFmtCode ?? this.numFmtCode,
    );
  }
}

/// Editable sheet model carrying both cell data and original OOXML metadata.
class XlsxSheetModel {
  String name;
  String xmlPath;
  String sheetId;
  String relId;
  int? tabColor;
  bool isHidden;
  List<List<String>> rows; // raw input (formulas start with `=`)
  Map<String, int> cellStyleIdx; // 'r:c' -> original xf index in styles.xml
  Map<String, XlsxCellStyle> styleOverrides; // 'r:c' -> user-edited style
  Map<int, double> colWidths; // col0 -> width in pixels
  Map<int, double> rowHeights; // row0 -> height in pixels
  List<XlsxMergeRange> merges;
  int freezeRows;
  int freezeCols;
  bool isDirty;
  bool isNew;
  bool mergesDirty;
  bool dimsDirty;
  bool freezeDirty;
  final Set<String> dirtyCells; // 'r:c'

  XlsxSheetModel({
    required this.name,
    required this.xmlPath,
    this.sheetId = '1',
    this.relId = 'rId1',
    this.tabColor,
    this.isHidden = false,
    required this.rows,
    Map<String, int>? cellStyleIdx,
    Map<String, XlsxCellStyle>? styleOverrides,
    Map<int, double>? colWidths,
    Map<int, double>? rowHeights,
    List<XlsxMergeRange>? merges,
    this.freezeRows = 0,
    this.freezeCols = 0,
    this.isDirty = false,
    this.isNew = false,
    this.mergesDirty = false,
    this.dimsDirty = false,
    this.freezeDirty = false,
    Set<String>? dirtyCells,
  })  : cellStyleIdx = cellStyleIdx ?? {},
        styleOverrides = styleOverrides ?? {},
        colWidths = colWidths ?? {},
        rowHeights = rowHeights ?? {},
        merges = merges ?? [],
        dirtyCells = dirtyCells ?? {};

  XlsxSheetModel deepCopy() => XlsxSheetModel(
        name: name,
        xmlPath: xmlPath,
        sheetId: sheetId,
        relId: relId,
        tabColor: tabColor,
        isHidden: isHidden,
        rows: rows.map((r) => List<String>.from(r)).toList(),
        cellStyleIdx: Map<String, int>.from(cellStyleIdx),
        styleOverrides: Map<String, XlsxCellStyle>.from(styleOverrides),
        colWidths: Map<int, double>.from(colWidths),
        rowHeights: Map<int, double>.from(rowHeights),
        merges: List<XlsxMergeRange>.from(merges),
        freezeRows: freezeRows,
        freezeCols: freezeCols,
        isDirty: isDirty,
        isNew: isNew,
        mergesDirty: mergesDirty,
        dimsDirty: dimsDirty,
        freezeDirty: freezeDirty,
        dirtyCells: Set<String>.from(dirtyCells),
      );

  void markCellDirty(int r, int c) {
    isDirty = true;
    dirtyCells.add('$r:$c');
  }
}

/// Non-destructive, zero-damage XLSX / CSV workbook engine.
class OoxmlXlsxWorkbook {
  final OoxmlVault vault;
  final bool isXlsx;
  final OoxmlThemePalette theme;
  final List<XlsxCellStyle> resolvedStyles;
  final List<XlsxSheetModel> sheets;
  final List<String> complexFeatures;
  bool structureDirty;

  OoxmlXlsxWorkbook({
    required this.vault,
    required this.isXlsx,
    required this.theme,
    required this.resolvedStyles,
    required this.sheets,
    required this.complexFeatures,
    this.structureDirty = false,
  });

  static const Map<int, String> _builtInNumFmts = {
    0: 'General',
    1: '0',
    2: '0.00',
    3: '#,##0',
    4: '#,##0.00',
    9: '0%',
    10: '0.00%',
    14: 'mm-dd-yy',
    15: 'd-mmm-yy',
    16: 'd-mmm',
    22: 'm/d/yy h:mm',
    37: '#,##0;(#,##0)',
    49: '@',
  };

  /// Parses an `.xlsx` file while preserving EVERY untouched XML part intact.
  factory OoxmlXlsxWorkbook.parseXlsx(Uint8List bytes) {
    final vault = OoxmlVault.fromBytes(bytes);
    final theme = OoxmlThemePalette.fromXml(vault.parseXmlPart('xl/theme/theme1.xml'));
    final resolvedStyles = _parseStyles(vault, theme);
    final sharedStrings = _parseSharedStrings(vault);
    final complex = vault.detectComplexFeatures();

    // True `.rels`-based sheet resolution
    final wbRels = vault.parseRels('xl/workbook.xml');
    final wbDoc = vault.parseXmlPart('xl/workbook.xml');
    final sheets = <XlsxSheetModel>[];

    if (wbDoc != null) {
      int fallbackIdx = 1;
      for (final el in wbDoc.findAllElements('sheet')) {
        final name = el.getAttribute('name') ?? 'Sheet$fallbackIdx';
        final sheetId = el.getAttribute('sheetId') ?? '$fallbackIdx';
        final relId = el.getAttribute('r:id') ?? '';
        final state = (el.getAttribute('state') ?? '').toLowerCase();
        String xmlPath = '';
        if (relId.isNotEmpty && wbRels.containsKey(relId)) {
          xmlPath = wbRels[relId]!.resolvedPath;
        }
        if (xmlPath.isEmpty || !vault.hasPart(xmlPath)) {
          xmlPath = 'xl/worksheets/sheet$fallbackIdx.xml';
        }
        sheets.add(_parseWorksheet(vault, xmlPath, name, sheetId, relId, state == 'hidden' || state == 'veryhidden', sharedStrings, theme));
        fallbackIdx++;
      }
    }

    if (sheets.isEmpty) {
      final discovered = vault.listParts(prefix: 'xl/worksheets/sheet', suffix: '.xml');
      for (int i = 0; i < discovered.length; i++) {
        sheets.add(_parseWorksheet(vault, discovered[i], 'Sheet${i + 1}', '${i + 1}', 'rId${i + 1}', false, sharedStrings, theme));
      }
    }

    if (sheets.isEmpty) {
      sheets.add(XlsxSheetModel(name: 'Sheet1', xmlPath: 'xl/worksheets/sheet1.xml', rows: [['', '', '']]));
    }

    return OoxmlXlsxWorkbook(
      vault: vault,
      isXlsx: true,
      theme: theme,
      resolvedStyles: resolvedStyles,
      sheets: sheets,
      complexFeatures: complex,
    );
  }

  /// Parses a CSV file into the exact same workbook model for unified editing.
  factory OoxmlXlsxWorkbook.parseCsv(Uint8List bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final rows = <List<String>>[];
    final cur = <String>[];
    final buf = StringBuffer();
    bool inQ = false;
    for (int i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQ) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQ = false;
          }
        } else {
          buf.write(ch);
        }
      } else {
        if (ch == '"') {
          inQ = true;
        } else if (ch == ',') {
          cur.add(buf.toString());
          buf.clear();
        } else if (ch == '\r') {
          if (i + 1 < text.length && text[i + 1] == '\n') i++;
          cur.add(buf.toString());
          buf.clear();
          rows.add(List<String>.from(cur));
          cur.clear();
        } else if (ch == '\n') {
          cur.add(buf.toString());
          buf.clear();
          rows.add(List<String>.from(cur));
          cur.clear();
        } else {
          buf.write(ch);
        }
      }
    }
    if (buf.isNotEmpty || cur.isNotEmpty) {
      cur.add(buf.toString());
      rows.add(cur);
    }
    if (rows.isEmpty) rows.add(['', '', '']);
    return OoxmlXlsxWorkbook(
      vault: OoxmlVault.empty(),
      isXlsx: false,
      theme: OoxmlThemePalette.fallback,
      resolvedStyles: const [XlsxCellStyle()],
      sheets: [XlsxSheetModel(name: 'Sheet1', xmlPath: '', rows: rows)],
      complexFeatures: const [],
    );
  }

  /// Creates a fresh blank workbook in memory.
  factory OoxmlXlsxWorkbook.blank() {
    final bytes = OoxmlTemplates.buildXlsx(
      sheetName: 'Sheet1',
      rows: const [
        ['', '', '', ''],
        ['', '', '', ''],
      ],
    );
    return OoxmlXlsxWorkbook.parseXlsx(bytes);
  }

  XlsxCellStyle styleFor(XlsxSheetModel sheet, int r, int c) {
    final k = '$r:$c';
    final ov = sheet.styleOverrides[k];
    if (ov != null) return ov;
    final idx = sheet.cellStyleIdx[k];
    if (idx != null && idx >= 0 && idx < resolvedStyles.length) {
      return resolvedStyles[idx];
    }
    return const XlsxCellStyle();
  }

  Map<String, List<List<String>>> get sheetsByName => {
        for (final s in sheets) s.name: s.rows,
      };

  static List<String> _parseSharedStrings(OoxmlVault vault) {
    final doc = vault.parseXmlPart('xl/sharedStrings.xml');
    if (doc == null) return const [];
    final out = <String>[];
    for (final si in doc.findAllElements('si')) {
      out.add(si.findAllElements('t').map((e) => e.innerText).join());
    }
    return out;
  }

  static int? _resolveExcelColor(XmlElement? el, OoxmlThemePalette theme) {
    if (el == null) return null;
    final rgb = el.getAttribute('rgb');
    if (rgb != null && rgb.isNotEmpty) {
      return OoxmlThemePalette.parseHexColor(rgb);
    }
    final themeAttr = int.tryParse(el.getAttribute('theme') ?? '');
    if (themeAttr != null) {
      final base = theme.byExcelIndex(themeAttr);
      if (base != null) {
        final tint = double.tryParse(el.getAttribute('tint') ?? '') ?? 0.0;
        return OoxmlThemePalette.applyTint(base, tint);
      }
    }
    final idxAttr = int.tryParse(el.getAttribute('indexed') ?? '');
    if (idxAttr != null && idxAttr >= 0 && idxAttr < kExcelIndexedColors.length) {
      return kExcelIndexedColors[idxAttr];
    }
    return null;
  }

  static List<XlsxCellStyle> _parseStyles(OoxmlVault vault, OoxmlThemePalette theme) {
    final doc = vault.parseXmlPart('xl/styles.xml');
    if (doc == null) return [const XlsxCellStyle()];

    // 1. Number formats
    final numFmts = Map<int, String>.from(_builtInNumFmts);
    for (final nf in doc.findAllElements('numFmt')) {
      final id = int.tryParse(nf.getAttribute('numFmtId') ?? '');
      final code = nf.getAttribute('formatCode') ?? '';
      if (id != null && code.isNotEmpty) numFmts[id] = code;
    }

    // 2. Fonts
    final fonts = <({bool b, bool i, bool u, bool s, double sz, String? name, int? color})>[];
    final fontsEl = doc.findAllElements('fonts').toList();
    if (fontsEl.isNotEmpty) {
      for (final f in fontsEl.first.findElements('font')) {
        final b = f.findElements('b').isNotEmpty;
        final it = f.findElements('i').isNotEmpty;
        final u = f.findElements('u').isNotEmpty;
        final st = f.findElements('strike').isNotEmpty;
        final szEl = f.getElement('sz');
        final sz = double.tryParse(szEl?.getAttribute('val') ?? '') ?? 11.0;
        final nameEl = f.getElement('name');
        final clr = _resolveExcelColor(f.getElement('color'), theme);
        fonts.add((b: b, i: it, u: u, s: st, sz: sz, name: nameEl?.getAttribute('val'), color: clr));
      }
    }

    // 3. Fills
    final fills = <int?>[];
    final fillsEl = doc.findAllElements('fills').toList();
    if (fillsEl.isNotEmpty) {
      for (final f in fillsEl.first.findElements('fill')) {
        final pf = f.getElement('patternFill');
        final pt = (pf?.getAttribute('patternType') ?? 'none').toLowerCase();
        if (pt == 'solid' && pf != null) {
          fills.add(_resolveExcelColor(pf.getElement('fgColor'), theme));
        } else {
          fills.add(null);
        }
      }
    }

    // 4. Borders
    final borders = <({bool t, bool r, bool b, bool l, int? color})>[];
    final bordersEl = doc.findAllElements('borders').toList();
    if (bordersEl.isNotEmpty) {
      for (final bEl in bordersEl.first.findElements('border')) {
        bool hasEdge(String tag) {
          final e = bEl.getElement(tag);
          final style = e?.getAttribute('style') ?? '';
          return style.isNotEmpty && style != 'none';
        }

        final colorEl = bEl.getElement('bottom')?.getElement('color') ??
            bEl.getElement('top')?.getElement('color') ??
            bEl.getElement('left')?.getElement('color') ??
            bEl.getElement('right')?.getElement('color');
        borders.add((
          t: hasEdge('top'),
          r: hasEdge('right'),
          b: hasEdge('bottom'),
          l: hasEdge('left'),
          color: _resolveExcelColor(colorEl, theme),
        ));
      }
    }

    // 5. cellXfs
    final out = <XlsxCellStyle>[];
    final xfsEl = doc.findAllElements('cellXfs').toList();
    if (xfsEl.isNotEmpty) {
      for (final xf in xfsEl.first.findElements('xf')) {
        final fontId = int.tryParse(xf.getAttribute('fontId') ?? '') ?? 0;
        final fillId = int.tryParse(xf.getAttribute('fillId') ?? '') ?? 0;
        final borderId = int.tryParse(xf.getAttribute('borderId') ?? '') ?? 0;
        final numFmtId = int.tryParse(xf.getAttribute('numFmtId') ?? '') ?? 0;
        final f = (fontId >= 0 && fontId < fonts.length) ? fonts[fontId] : null;
        final bg = (fillId >= 0 && fillId < fills.length) ? fills[fillId] : null;
        final bd = (borderId >= 0 && borderId < borders.length) ? borders[borderId] : null;
        final align = xf.getElement('alignment');
        out.add(XlsxCellStyle(
          bold: f?.b ?? false,
          italic: f?.i ?? false,
          underline: f?.u ?? false,
          strike: f?.s ?? false,
          fontSize: f?.sz ?? 11.0,
          fontFamily: f?.name,
          textColor: f?.color,
          bgColor: bg,
          borderTop: bd?.t ?? false,
          borderRight: bd?.r ?? false,
          borderBottom: bd?.b ?? false,
          borderLeft: bd?.l ?? false,
          borderColor: bd?.color,
          hAlign: align?.getAttribute('horizontal') ?? '',
          vAlign: align?.getAttribute('vertical') ?? 'center',
          wrapText: align?.getAttribute('wrapText') == '1' ||
              align?.getAttribute('wrapText') == 'true',
          numFmtCode: numFmts[numFmtId] ?? 'General',
        ));
      }
    }
    if (out.isEmpty) out.add(const XlsxCellStyle());
    return out;
  }

  static XlsxSheetModel _parseWorksheet(
    OoxmlVault vault,
    String xmlPath,
    String name,
    String sheetId,
    String relId,
    bool isHidden,
    List<String> sharedStrings,
    OoxmlThemePalette theme,
  ) {
    final doc = vault.parseXmlPart(xmlPath);
    final rows = <List<String>>[];
    final cellStyleIdx = <String, int>{};
    final colWidths = <int, double>{};
    final rowHeights = <int, double>{};
    final merges = <XlsxMergeRange>[];
    int? tabColor;
    int freezeRows = 0;
    int freezeCols = 0;

    if (doc != null) {
      // Tab color
      final tabEl = doc.findAllElements('tabColor').toList();
      if (tabEl.isNotEmpty) {
        tabColor = _resolveExcelColor(tabEl.first, theme);
      }

      // Freeze panes
      for (final pane in doc.findAllElements('pane')) {
        final state = (pane.getAttribute('state') ?? '').toLowerCase();
        if (state == 'frozen' || state == 'frozensplit') {
          freezeCols = (double.tryParse(pane.getAttribute('xSplit') ?? '') ?? 0).round();
          freezeRows = (double.tryParse(pane.getAttribute('ySplit') ?? '') ?? 0).round();
          break;
        }
      }

      // Column widths (Excel char width -> approx pixels)
      for (final col in doc.findAllElements('col')) {
        final minC = int.tryParse(col.getAttribute('min') ?? '') ?? 1;
        final maxC = int.tryParse(col.getAttribute('max') ?? '') ?? minC;
        final wChars = double.tryParse(col.getAttribute('width') ?? '');
        if (wChars != null && wChars > 0) {
          final px = (wChars * 7.8 + 14.0).clamp(48.0, 420.0);
          for (int c = minC - 1; c <= math.min(maxC - 1, 200); c++) {
            colWidths[c] = px;
          }
        }
      }

      // Merged cells
      for (final mc in doc.findAllElements('mergeCell')) {
        final ref = mc.getAttribute('ref') ?? '';
        final parsed = XlsxMergeRange.parse(ref);
        if (parsed != null) merges.add(parsed);
      }

      // Cell data + formulas + style indices
      int maxCols = 4;
      for (final rowEl in doc.findAllElements('row')) {
        final rowIdxAttr = int.tryParse(rowEl.getAttribute('r') ?? '');
        final targetIdx = rowIdxAttr != null ? rowIdxAttr - 1 : rows.length;
        while (rows.length <= targetIdx) {
          rows.add([]);
        }
        final ht = double.tryParse(rowEl.getAttribute('ht') ?? '');
        if (ht != null && ht > 0) {
          rowHeights[targetIdx] = (ht * 1.45).clamp(26.0, 220.0);
        }
        final rowCells = rows[targetIdx];
        for (final c in rowEl.findElements('c')) {
          final ref = c.getAttribute('r') ?? '';
          final parsedRef = ref.isNotEmpty ? SpreadsheetFormulaEngine.parseCellRef(ref) : null;
          final colIdx = parsedRef != null ? parsedRef.$2 : rowCells.length;
          if (colIdx > 250) continue;
          while (rowCells.length <= colIdx) {
            rowCells.add('');
          }
          final sAttr = int.tryParse(c.getAttribute('s') ?? '');
          if (sAttr != null) cellStyleIdx['$targetIdx:$colIdx'] = sAttr;

          final fEl = c.getElement('f');
          String value = '';
          if (fEl != null && fEl.innerText.trim().isNotEmpty) {
            value = '=${fEl.innerText.trim()}';
          } else {
            final type = c.getAttribute('t') ?? '';
            if (type == 's') {
              final v = c.getElement('v')?.innerText ?? '';
              final sIdx = int.tryParse(v);
              if (sIdx != null && sIdx >= 0 && sIdx < sharedStrings.length) {
                value = sharedStrings[sIdx];
              }
            } else if (type == 'inlineStr') {
              value = c.findAllElements('t').map((e) => e.innerText).join();
            } else if (type == 'b') {
              value = c.getElement('v')?.innerText == '1' ? 'TRUE' : 'FALSE';
            } else {
              value = c.getElement('v')?.innerText ?? '';
            }
          }
          rowCells[colIdx] = value;
          if (colIdx + 1 > maxCols) maxCols = colIdx + 1;
        }
      }
      for (final r in rows) {
        while (r.length < maxCols) {
          r.add('');
        }
      }
    }

    if (rows.isEmpty) rows.add(['', '', '', '']);
    return XlsxSheetModel(
      name: name,
      xmlPath: xmlPath,
      sheetId: sheetId,
      relId: relId,
      tabColor: tabColor,
      isHidden: isHidden,
      rows: rows,
      cellStyleIdx: cellStyleIdx,
      colWidths: colWidths,
      rowHeights: rowHeights,
      merges: merges,
      freezeRows: freezeRows,
      freezeCols: freezeCols,
    );
  }

  /// Adds a new blank sheet cleanly into the workbook structure.
  XlsxSheetModel addSheet(String name) {
    final nextNum = _nextSheetNumber();
    final xmlPath = 'xl/worksheets/sheet$nextNum.xml';
    final sheetId = '$nextNum';
    final relId = isXlsx
        ? vault.addRelationship(
            partPath: 'xl/workbook.xml',
            type: 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet',
            target: 'worksheets/sheet$nextNum.xml',
          )
        : 'rId$nextNum';
    if (isXlsx) {
      vault.ensureOverrideContentType(
        xmlPath,
        'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml',
      );
    }
    final model = XlsxSheetModel(
      name: name,
      xmlPath: xmlPath,
      sheetId: sheetId,
      relId: relId,
      rows: [
        ['', '', '', ''],
        ['', '', '', ''],
      ],
      isDirty: true,
      isNew: true,
    );
    sheets.add(model);
    structureDirty = true;
    return model;
  }

  int _nextSheetNumber() {
    int n = sheets.length + 1;
    while (vault.hasPart('xl/worksheets/sheet$n.xml')) {
      n++;
    }
    return n;
  }

  /// Surgical, non-destructive serialization back to `.xlsx` or `.csv` bytes.
  Uint8List saveToBytes({int activeSheetIndex = 0}) {
    if (!isXlsx) {
      final safe = sheets.isNotEmpty
          ? sheets[activeSheetIndex.clamp(0, sheets.length - 1)].rows
          : const <List<String>>[];
      final sb = StringBuffer();
      for (int r = 0; r < safe.length; r++) {
        for (int c = 0; c < safe[r].length; c++) {
          if (c > 0) sb.write(',');
          final v = safe[r][c];
          if (v.contains(',') || v.contains('"') || v.contains('\n')) {
            sb.write('"${v.replaceAll('"', '""')}"');
          } else {
            sb.write(v);
          }
        }
        if (r < safe.length - 1) sb.writeln();
      }
      return Uint8List.fromList(utf8.encode(sb.toString()));
    }

    // Load styles.xml once for appending any new user-edited styles cleanly
    final stylesDoc = vault.parseXmlPart('xl/styles.xml');
    bool stylesModified = false;

    int? ensureStyleFor(XlsxCellStyle style) {
      if (stylesDoc == null) return null;
      final root = stylesDoc.rootElement;
      final fonts = _ensureChild(root, 'fonts');
      final fills = _ensureChild(root, 'fills');
      final borders = _ensureChild(root, 'borders');
      final cellXfs = _ensureChild(root, 'cellXfs');
      final numFmts = _ensureChild(root, 'numFmts', insertFirst: true);

      // Font node
      final fontEl = XmlElement(XmlName('font'), [], [
        if (style.bold) XmlElement(XmlName('b')),
        if (style.italic) XmlElement(XmlName('i')),
        if (style.underline) XmlElement(XmlName('u')),
        if (style.strike) XmlElement(XmlName('strike')),
        XmlElement(XmlName('sz'), [XmlAttribute(XmlName('val'), style.fontSize.toStringAsFixed(0))]),
        XmlElement(XmlName('color'), [
          XmlAttribute(XmlName('rgb'), OoxmlThemePalette.toExcelArgb(style.textColor ?? 0xFF111827)),
        ]),
        XmlElement(XmlName('name'), [XmlAttribute(XmlName('val'), style.fontFamily ?? 'Calibri')]),
      ]);
      final fontId = fonts.childElements.length;
      fonts.children.add(fontEl);
      fonts.setAttribute('count', '${fonts.childElements.length}');

      // Fill node
      final fillEl = style.bgColor != null
          ? XmlElement(XmlName('fill'), [], [
              XmlElement(XmlName('patternFill'), [XmlAttribute(XmlName('patternType'), 'solid')], [
                XmlElement(XmlName('fgColor'), [
                  XmlAttribute(XmlName('rgb'), OoxmlThemePalette.toExcelArgb(style.bgColor!)),
                ]),
              ]),
            ])
          : XmlElement(XmlName('fill'), [], [
              XmlElement(XmlName('patternFill'), [XmlAttribute(XmlName('patternType'), 'none')]),
            ]);
      final fillId = fills.childElements.length;
      fills.children.add(fillEl);
      fills.setAttribute('count', '${fills.childElements.length}');

      // Border node
      XmlElement edge(String tag, bool on) => on
          ? XmlElement(XmlName(tag), [XmlAttribute(XmlName('style'), 'thin')], [
              XmlElement(XmlName('color'), [
                XmlAttribute(XmlName('rgb'), OoxmlThemePalette.toExcelArgb(style.borderColor ?? 0xFF9CA3AF)),
              ]),
            ])
          : XmlElement(XmlName(tag));
      final borderId = borders.childElements.length;
      borders.children.add(XmlElement(XmlName('border'), [], [
        edge('left', style.borderLeft),
        edge('right', style.borderRight),
        edge('top', style.borderTop),
        edge('bottom', style.borderBottom),
        XmlElement(XmlName('diagonal')),
      ]));
      borders.setAttribute('count', '${borders.childElements.length}');

      // Number format ID
      int numFmtId = 0;
      final fmtEntry = _builtInNumFmts.entries.where((e) => e.value == style.numFmtCode);
      if (fmtEntry.isNotEmpty) {
        numFmtId = fmtEntry.first.key;
      } else if (style.numFmtCode.isNotEmpty && style.numFmtCode != 'General') {
        int nextId = 164;
        for (final nf in numFmts.findElements('numFmt')) {
          final existingCode = nf.getAttribute('formatCode') ?? '';
          final existingId = int.tryParse(nf.getAttribute('numFmtId') ?? '') ?? 164;
          if (existingCode == style.numFmtCode) {
            numFmtId = existingId;
            break;
          }
          if (existingId >= nextId) nextId = existingId + 1;
        }
        if (numFmtId == 0) {
          numFmtId = nextId;
          numFmts.children.add(XmlElement(XmlName('numFmt'), [
            XmlAttribute(XmlName('numFmtId'), '$numFmtId'),
            XmlAttribute(XmlName('formatCode'), style.numFmtCode),
          ]));
          numFmts.setAttribute('count', '${numFmts.childElements.length}');
        }
      }

      // Alignment
      final xfChildren = <XmlNode>[];
      if (style.hAlign.isNotEmpty || style.vAlign.isNotEmpty || style.wrapText) {
        xfChildren.add(XmlElement(XmlName('alignment'), [
          if (style.hAlign.isNotEmpty) XmlAttribute(XmlName('horizontal'), style.hAlign),
          if (style.vAlign.isNotEmpty) XmlAttribute(XmlName('vertical'), style.vAlign),
          if (style.wrapText) XmlAttribute(XmlName('wrapText'), '1'),
        ]));
      }
      final xfId = cellXfs.childElements.length;
      cellXfs.children.add(XmlElement(
        XmlName('xf'),
        [
          XmlAttribute(XmlName('numFmtId'), '$numFmtId'),
          XmlAttribute(XmlName('fontId'), '$fontId'),
          XmlAttribute(XmlName('fillId'), '$fillId'),
          XmlAttribute(XmlName('borderId'), '$borderId'),
          XmlAttribute(XmlName('xfId'), '0'),
          XmlAttribute(XmlName('applyFont'), '1'),
          XmlAttribute(XmlName('applyFill'), '1'),
          XmlAttribute(XmlName('applyBorder'), '1'),
          XmlAttribute(XmlName('applyNumberFormat'), '1'),
          if (xfChildren.isNotEmpty) XmlAttribute(XmlName('applyAlignment'), '1'),
        ],
        xfChildren,
      ));
      cellXfs.setAttribute('count', '${cellXfs.childElements.length}');
      stylesModified = true;
      return xfId;
    }

    // Patch ONLY dirty sheets! Untouched sheets remain 100% byte-identical.
    for (final sheet in sheets) {
      if (!sheet.isDirty && !sheet.isNew && !sheet.mergesDirty && !sheet.dimsDirty && !sheet.freezeDirty) {
        continue;
      }
      if (sheet.xmlPath.isEmpty) continue;

      final existingDoc = sheet.isNew ? null : vault.parseXmlPart(sheet.xmlPath);
      final XmlDocument doc = existingDoc ??
          XmlDocument.parse(
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData/></worksheet>',
          );
      final root = doc.rootElement;
      final sheetData = _ensureChild(root, 'sheetData');

      // Patch freeze panes safely
      if (sheet.freezeDirty) {
        final views = _ensureChild(root, 'sheetViews', insertFirst: true);
        final view = _ensureChild(views, 'sheetView');
        if (view.getAttribute('workbookViewId') == null) {
          view.setAttribute('workbookViewId', '0');
        }
        view.children.removeWhere((n) => n is XmlElement && n.name.local == 'pane');
        if (sheet.freezeRows > 0 || sheet.freezeCols > 0) {
          final topLeft = '${SpreadsheetFormulaEngine.colLabel(sheet.freezeCols)}${sheet.freezeRows + 1}';
          view.children.insert(
            0,
            XmlElement(XmlName('pane'), [
              if (sheet.freezeCols > 0) XmlAttribute(XmlName('xSplit'), '${sheet.freezeCols}'),
              if (sheet.freezeRows > 0) XmlAttribute(XmlName('ySplit'), '${sheet.freezeRows}'),
              XmlAttribute(XmlName('topLeftCell'), topLeft),
              XmlAttribute(XmlName('activePane'), sheet.freezeRows > 0 && sheet.freezeCols > 0 ? 'bottomRight' : (sheet.freezeRows > 0 ? 'bottomLeft' : 'topRight')),
              XmlAttribute(XmlName('state'), 'frozen'),
            ]),
          );
        }
      }

      // Patch column widths safely
      if (sheet.dimsDirty && sheet.colWidths.isNotEmpty) {
        final colsEl = _ensureChild(root, 'cols', insertBeforeLocal: 'sheetData');
        for (final entry in sheet.colWidths.entries) {
          final col1 = entry.key + 1;
          final wChars = ((entry.value - 14.0) / 7.8).clamp(5.0, 60.0);
          colsEl.children.removeWhere(
            (n) =>
                n is XmlElement &&
                n.name.local == 'col' &&
                n.getAttribute('min') == '$col1' &&
                n.getAttribute('max') == '$col1',
          );
          colsEl.children.add(XmlElement(XmlName('col'), [
            XmlAttribute(XmlName('min'), '$col1'),
            XmlAttribute(XmlName('max'), '$col1'),
            XmlAttribute(XmlName('width'), wChars.toStringAsFixed(2)),
            XmlAttribute(XmlName('customWidth'), '1'),
          ]));
        }
      }

      // Surgical cell-level patching inside existing <row> / <c> nodes
      final rowMap = <int, XmlElement>{};
      for (final rEl in sheetData.findElements('row')) {
        final rNum = int.tryParse(rEl.getAttribute('r') ?? '');
        if (rNum != null) rowMap[rNum - 1] = rEl;
      }

      final keysToPatch = sheet.isNew
          ? _allCellCoords(sheet.rows)
          : sheet.dirtyCells;
      for (final key in keysToPatch) {
        final parts = key.split(':');
        if (parts.length != 2) continue;
        final r = int.tryParse(parts[0]);
        final c = int.tryParse(parts[1]);
        if (r == null || c == null || r < 0 || c < 0) continue;
        final val = (r < sheet.rows.length && c < sheet.rows[r].length)
            ? sheet.rows[r][c]
            : '';
        final cellRef = '${SpreadsheetFormulaEngine.colLabel(c)}${r + 1}';

        final rowEl = rowMap.putIfAbsent(r, () {
          final created = XmlElement(XmlName('row'), [XmlAttribute(XmlName('r'), '${r + 1}')]);
          // Insert in ascending row order
          int insertAt = sheetData.children.length;
          for (int i = 0; i < sheetData.children.length; i++) {
            final n = sheetData.children[i];
            if (n is XmlElement && n.name.local == 'row') {
              final existingR = int.tryParse(n.getAttribute('r') ?? '') ?? 999999;
              if (existingR > r + 1) {
                insertAt = i;
                break;
              }
            }
          }
          sheetData.children.insert(insertAt, created);
          return created;
        });

        XmlElement? cellEl;
        for (final existingC in rowEl.findElements('c')) {
          if (existingC.getAttribute('r') == cellRef) {
            cellEl = existingC;
            break;
          }
        }
        if (cellEl == null) {
          cellEl = XmlElement(XmlName('c'), [XmlAttribute(XmlName('r'), cellRef)]);
          rowEl.children.add(cellEl);
        }

        // Preserve existing style index unless user overrode this cell's style
        final styleOv = sheet.styleOverrides[key];
        if (styleOv != null) {
          final newIdx = ensureStyleFor(styleOv);
          if (newIdx != null) {
            cellEl.setAttribute('s', '$newIdx');
            sheet.cellStyleIdx[key] = newIdx;
          }
        }

        // Replace ONLY value/formula children (`f`, `v`, `is`) while keeping attributes
        cellEl.children.clear();
        cellEl.removeAttribute('t');
        if (val.isEmpty) {
          // keep empty styled cell cleanly
        } else if (val.startsWith('=') && val.length > 1) {
          cellEl.children.add(XmlElement(XmlName('f'), [], [XmlText(val.substring(1))]));
        } else {
          final numParsed = num.tryParse(val);
          final isCleanNum = numParsed != null &&
              (val == '0' || !RegExp(r'^0\d+').hasMatch(val));
          if (isCleanNum) {
            cellEl.children.add(XmlElement(XmlName('v'), [], [XmlText(val)]));
          } else {
            cellEl.setAttribute('t', 'inlineStr');
            cellEl.children.add(XmlElement(XmlName('is'), [], [
              XmlElement(
                XmlName('t'),
                [XmlAttribute(XmlName('xml:space'), 'preserve')],
                [XmlText(val)],
              ),
            ]));
          }
        }
      }

      // Patch merged cells if modified
      if (sheet.mergesDirty) {
        root.children.removeWhere((n) => n is XmlElement && n.name.local == 'mergeCells');
        if (sheet.merges.isNotEmpty) {
          final mcEl = XmlElement(
            XmlName('mergeCells'),
            [XmlAttribute(XmlName('count'), '${sheet.merges.length}')],
            [
              for (final m in sheet.merges)
                XmlElement(XmlName('mergeCell'), [XmlAttribute(XmlName('ref'), m.toRef())]),
            ],
          );
          // Insert after sheetData per ECMA-376 ordering
          final sdIdx = root.children.indexOf(sheetData);
          if (sdIdx >= 0 && sdIdx + 1 <= root.children.length) {
            root.children.insert(sdIdx + 1, mcEl);
          } else {
            root.children.add(mcEl);
          }
        }
      }

      vault.writeXmlPart(sheet.xmlPath, doc);
      sheet.isDirty = false;
      sheet.isNew = false;
      sheet.mergesDirty = false;
      sheet.dimsDirty = false;
      sheet.freezeDirty = false;
      sheet.dirtyCells.clear();
    }

    if (stylesModified && stylesDoc != null) {
      vault.writeXmlPart('xl/styles.xml', stylesDoc);
    }

    // Patch workbook.xml sheet list if sheets were added/renamed/reordered/deleted
    if (structureDirty) {
      final wbDoc = vault.parseXmlPart('xl/workbook.xml');
      if (wbDoc != null) {
        final sheetsEl = _ensureChild(wbDoc.rootElement, 'sheets');
        sheetsEl.children.clear();
        for (final s in sheets) {
          sheetsEl.children.add(XmlElement(XmlName('sheet'), [
            XmlAttribute(XmlName('name'), s.name),
            XmlAttribute(XmlName('sheetId'), s.sheetId),
            XmlAttribute(XmlName('r:id'), s.relId),
            if (s.isHidden) XmlAttribute(XmlName('state'), 'hidden'),
          ]));
        }
        vault.writeXmlPart('xl/workbook.xml', wbDoc);
      }
      structureDirty = false;
    }

    return vault.encodeToBytes();
  }

  static Set<String> _allCellCoords(List<List<String>> rows) {
    final out = <String>{};
    for (int r = 0; r < rows.length; r++) {
      for (int c = 0; c < rows[r].length; c++) {
        if (rows[r][c].isNotEmpty) out.add('$r:$c');
      }
    }
    return out;
  }

  static XmlElement _ensureChild(
    XmlElement parent,
    String localName, {
    bool insertFirst = false,
    String? insertBeforeLocal,
  }) {
    for (final child in parent.childElements) {
      if (child.name.local == localName) return child;
    }
    final created = XmlElement(XmlName(localName));
    if (insertFirst) {
      parent.children.insert(0, created);
    } else if (insertBeforeLocal != null) {
      final idx = parent.children.indexWhere(
        (n) => n is XmlElement && n.name.local == insertBeforeLocal,
      );
      if (idx >= 0) {
        parent.children.insert(idx, created);
      } else {
        parent.children.add(created);
      }
    } else {
      parent.children.add(created);
    }
    return created;
  }
}

/// Maps ARGB int safely to a Flutter [Color].
Color? xlsxArgbToColor(int? argb) => argb == null ? null : Color(argb);
