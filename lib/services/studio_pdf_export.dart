import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'export_service.dart';
import 'office_zip_codec.dart';
import 'ooxml_docx_engine.dart';
import 'ooxml_pptx_engine.dart';
import 'whiteboard_storage_service.dart';

/// Shared PDF exporter for AnyFile Studio modules (Word, Excel, PPT, Whiteboard).
/// Saves straight into `Download/Ibadia` on Android or triggers browser download on Web.
class StudioPdfExport {
  StudioPdfExport._();

  static pw.ThemeData? _cachedTheme;

  static Future<pw.ThemeData?> _loadMultilingualTheme() async {
    if (_cachedTheme != null) return _cachedTheme;
    try {
      final base = pw.Font.ttf(
        await rootBundle.load('assets/fonts/plus_jakarta_sans.ttf'),
      );
      final fallbacks = <pw.Font>[];
      try {
        fallbacks.add(
          pw.Font.ttf(
            await rootBundle.load('assets/fonts/noto_sans_malayalam.ttf'),
          ),
        );
      } catch (_) {}
      try {
        fallbacks.add(
          pw.Font.ttf(await rootBundle.load('assets/fonts/amiri.ttf')),
        );
      } catch (_) {}
      _cachedTheme = pw.ThemeData.withFont(
        base: base,
        bold: base,
        fontFallback: fallbacks,
      );
      return _cachedTheme;
    } catch (_) {
      return null;
    }
  }

  /// Styled PDF export for an [OoxmlDocxDocument] preserving headings, lists,
  /// tables, images, page setup, headers, and footers.
  static Future<bool> exportDocxDocument({
    required String title,
    required OoxmlDocxDocument document,
  }) async {
    final theme = await _loadMultilingualTheme();
    final doc = pw.Document(theme: theme);
    final ps = document.pageSetup;
    final pageFormat = PdfPageFormat(
      ps.widthPt,
      ps.heightPt,
      marginTop: ps.marginTopPt.clamp(24, 90),
      marginBottom: ps.marginBottomPt.clamp(24, 90),
      marginLeft: ps.marginLeftPt.clamp(24, 90),
      marginRight: ps.marginRightPt.clamp(24, 90),
    );

    final widgets = <pw.Widget>[];
    for (final b in document.blocks) {
      if (b is DocxParagraphBlock) {
        final run = b.primaryRun;
        final h = b.headingLevel;
        final size = run.fontSize ??
            (h == 0 ? 22.0 : (h == 1 ? 17.0 : (h == 2 ? 14.5 : (h == 3 ? 12.5 : 11.0))));
        final align = b.align == 'center'
            ? pw.TextAlign.center
            : (b.align == 'right' ? pw.TextAlign.right : (b.align == 'justify' ? pw.TextAlign.justify : pw.TextAlign.left));
        final text = b.listKind == DocxListKind.bullet
            ? '• ${b.plainText}'
            : b.plainText;
        widgets.add(
          pw.Padding(
            padding: pw.EdgeInsets.only(bottom: b.spaceAfterPt.clamp(2, 16)),
            child: pw.Text(
              text.isEmpty ? ' ' : text,
              textAlign: align,
              textDirection: b.rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
              style: pw.TextStyle(
                fontSize: size.clamp(8, 30),
                fontWeight: (run.bold || h >= 0) ? pw.FontWeight.bold : pw.FontWeight.normal,
                fontStyle: run.italic ? pw.FontStyle.italic : pw.FontStyle.normal,
                color: run.color != null ? PdfColor.fromInt(run.color!) : PdfColors.grey900,
              ),
            ),
          ),
        );
      } else if (b is DocxTableBlock) {
        widgets.add(
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 8),
            child: pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
              children: [
                for (final row in b.rows)
                  pw.TableRow(
                    children: [
                      for (final cell in row)
                        pw.Container(
                          padding: const pw.EdgeInsets.all(6),
                          color: cell.shadingColor != null
                              ? PdfColor.fromInt(cell.shadingColor!)
                              : null,
                          child: pw.Text(
                            cell.text.isEmpty ? ' ' : cell.text,
                            style: pw.TextStyle(
                              fontSize: 9.5,
                              fontWeight: cell.bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      } else if (b is DocxImageBlock) {
        try {
          final img = pw.MemoryImage(b.bytes);
          widgets.add(
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              child: pw.Center(
                child: pw.Image(img, width: b.widthPt.clamp(60, 460), fit: pw.BoxFit.contain),
              ),
            ),
          );
        } catch (_) {}
      } else if (b is DocxPageBreakBlock) {
        widgets.add(pw.NewPage());
      }
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        header: document.headerText.trim().isNotEmpty
            ? (_) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 10),
                  child: pw.Text(
                    document.headerText,
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
                  ),
                )
            : null,
        footer: document.footerText.trim().isNotEmpty
            ? (_) => pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 10),
                  child: pw.Text(
                    document.footerText,
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
                  ),
                )
            : null,
        build: (_) => widgets.isEmpty ? [pw.Text(' ')] : widgets,
      ),
    );
    final Uint8List bytes = await doc.save();
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: _stripExt(title),
    );
  }

  /// Styled landscape PDF export for an [OoxmlPptxDeck] preserving exact slide
  /// coordinates, backgrounds, shapes, text styles, images, and tables.
  static Future<bool> exportPptxDeck({
    required String title,
    required OoxmlPptxDeck deck,
  }) async {
    final theme = await _loadMultilingualTheme();
    final doc = pw.Document(theme: theme);
    final format = PdfPageFormat(deck.slideWidthPt, deck.slideHeightPt);

    for (final s in deck.slides) {
      doc.addPage(
        pw.Page(
          pageFormat: format,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Container(
            width: deck.slideWidthPt,
            height: deck.slideHeightPt,
            color: PdfColor.fromInt(s.bgColor),
            child: pw.Stack(
              children: [
                if (s.bgImageBytes != null)
                  pw.Positioned.fill(
                    child: pw.Image(pw.MemoryImage(s.bgImageBytes!), fit: pw.BoxFit.cover),
                  ),
                for (final el in s.elements)
                  if (el is PptxTextElement)
                    pw.Positioned(
                      left: el.xPt,
                      top: el.yPt,
                      child: pw.Container(
                        width: el.widthPt.clamp(12, deck.slideWidthPt),
                        height: el.heightPt.clamp(12, deck.slideHeightPt),
                        color: el.fillColor != null ? PdfColor.fromInt(el.fillColor!) : null,
                        padding: const pw.EdgeInsets.all(2),
                        child: pw.Text(
                          el.bullets && el.text.isNotEmpty
                              ? el.text.split('\n').map((l) => '• $l').join('\n')
                              : el.text,
                          textAlign: el.align == 'center'
                              ? pw.TextAlign.center
                              : (el.align == 'right' ? pw.TextAlign.right : pw.TextAlign.left),
                          style: pw.TextStyle(
                            fontSize: el.fontSizePt.clamp(7, 64),
                            fontWeight: el.bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                            fontStyle: el.italic ? pw.FontStyle.italic : pw.FontStyle.normal,
                            color: PdfColor.fromInt(el.textColor),
                          ),
                        ),
                      ),
                    )
                  else if (el is PptxImageElement)
                    pw.Positioned(
                      left: el.xPt,
                      top: el.yPt,
                      child: pw.Image(
                        pw.MemoryImage(el.bytes),
                        width: el.widthPt.clamp(12, deck.slideWidthPt),
                        height: el.heightPt.clamp(12, deck.slideHeightPt),
                        fit: pw.BoxFit.contain,
                      ),
                    )
                  else if (el is PptxTableElement)
                    pw.Positioned(
                      left: el.xPt,
                      top: el.yPt,
                      child: pw.SizedBox(
                        width: el.widthPt.clamp(40, deck.slideWidthPt),
                        child: pw.Table(
                          border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.6),
                          children: [
                            for (final row in el.rows)
                              pw.TableRow(
                                children: [
                                  for (final cell in row)
                                    pw.Container(
                                      padding: const pw.EdgeInsets.all(4),
                                      color: cell.bgColor != null
                                          ? PdfColor.fromInt(cell.bgColor!)
                                          : PdfColors.white,
                                      child: pw.Text(
                                        cell.text,
                                        style: pw.TextStyle(
                                          fontSize: 10,
                                          fontWeight: cell.bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                                          color: PdfColor.fromInt(cell.textColor),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      );
    }

    final Uint8List bytes = await doc.save();
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: _stripExt(title),
    );
  }

  static Future<bool> exportTextDocument({
    required String title,
    required String body,
  }) async {
    final doc = pw.Document();
    final lines = body.split('\n');
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (_) => [
          pw.Text(
            title,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.Divider(),
          pw.SizedBox(height: 8),
          for (final raw in lines) ...[
            if (raw.startsWith('# '))
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
                child: pw.Text(
                  raw.substring(2),
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              )
            else if (raw.startsWith('## '))
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 8, bottom: 3),
                child: pw.Text(
                  raw.substring(3),
                  style: pw.TextStyle(
                    fontSize: 13.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              )
            else if (raw.trim() == '---')
              pw.Divider(thickness: 0.7)
            else
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 3),
                child: pw.Text(
                  raw.isEmpty ? ' ' : raw,
                  style: const pw.TextStyle(fontSize: 11),
                ),
              ),
          ],
        ],
      ),
    );
    final Uint8List bytes = await doc.save();
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: _stripExt(title),
    );
  }

  static Future<bool> exportSpreadsheet({
    required String title,
    required String sheetName,
    required List<List<String>> rows,
  }) async {
    final doc = pw.Document();
    final safeRows = rows.isEmpty
        ? [
            [''],
          ]
        : rows;
    final int cols = safeRows.fold<int>(
      1,
      (maxC, r) => r.length > maxC ? r.length : maxC,
    );
    final normalized = safeRows
        .map(
          (r) => List<String>.generate(
            cols,
            (i) => i < r.length ? r[i] : '',
          ),
        )
        .toList();

    doc.addPage(
      pw.MultiPage(
        pageFormat: cols > 6 ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => [
          pw.Text(
            '$title — $sheetName',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            data: normalized,
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFF047857),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            border: pw.TableBorder.all(
              color: PdfColors.grey400,
              width: 0.5,
            ),
          ),
        ],
      ),
    );
    final Uint8List bytes = await doc.save();
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: _stripExt(title),
    );
  }

  static Future<bool> exportSlideDeck({
    required String title,
    required List<OfficeSlide> slides,
    int themeHex = 0xFFFFFFFF,
    int accentHex = 0xFF047857,
  }) async {
    final doc = pw.Document();
    final bg = PdfColor.fromInt(themeHex);
    final accent = PdfColor.fromInt(accentHex);
    final bool darkBg = themeHex == 0xFF0F172A || themeHex == 0xFF064E3B;
    final fg = darkBg ? PdfColors.white : PdfColors.grey900;

    for (final s in slides) {
      final bullets = s.body
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Container(
            color: bg,
            padding: const pw.EdgeInsets.all(42),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Container(height: 5, width: 84, color: accent),
                pw.SizedBox(height: 16),
                pw.Text(
                  s.title.isEmpty ? 'Slide ${s.number}' : s.title,
                  style: pw.TextStyle(
                    fontSize: 26,
                    fontWeight: pw.FontWeight.bold,
                    color: fg,
                  ),
                ),
                pw.SizedBox(height: 22),
                for (final b in bullets)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 10),
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          '•  ',
                          style: pw.TextStyle(
                            fontSize: 15,
                            fontWeight: pw.FontWeight.bold,
                            color: accent,
                          ),
                        ),
                        pw.Expanded(
                          child: pw.Text(
                            b,
                            style: pw.TextStyle(fontSize: 14, color: fg),
                          ),
                        ),
                      ],
                    ),
                  ),
                pw.Spacer(),
                pw.Text(
                  '$title  |  ${s.number} / ${slides.length}',
                  style: pw.TextStyle(
                    fontSize: 9,
                    color: darkBg ? PdfColors.grey300 : PdfColors.grey600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final Uint8List bytes = await doc.save();
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: _stripExt(title),
    );
  }

  static Future<bool> exportWhiteboardNote(SavedWhiteboardNote note) async {
    final doc = pw.Document();
    final bool dark = note.darkBoard;
    final bg = dark ? const PdfColor.fromInt(0xFF0F172A) : PdfColors.white;
    final fg = dark ? PdfColors.white : PdfColors.grey900;

    final lineTexts = note.lines
        .map((l) => l.spans.map((sp) => sp.text).join())
        .where((s) => s.trim().isNotEmpty)
        .toList();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(34),
          buildBackground: (_) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Container(color: bg),
          ),
        ),
        build: (_) => [
          pw.Text(
            note.title,
            style: pw.TextStyle(
              fontSize: 20,
              fontWeight: pw.FontWeight.bold,
              color: fg,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Whiteboard • ${note.lines.length} lines • ${note.strokes.length} strokes • ${note.images.length} images',
            style: pw.TextStyle(
              fontSize: 9.5,
              color: dark ? PdfColors.grey300 : PdfColors.grey600,
            ),
          ),
          pw.Divider(color: const PdfColor.fromInt(0xFF047857)),
          pw.SizedBox(height: 12),
          if (lineTexts.isEmpty)
            pw.Text(
              note.strokes.isNotEmpty
                  ? 'Handwritten drawing note (${note.strokes.length} strokes). Open in Whiteboard for full canvas view.'
                  : 'Empty Whiteboard note.',
              style: pw.TextStyle(fontSize: 12, color: fg),
            )
          else
            for (final line in lineTexts)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Text(
                  line,
                  style: pw.TextStyle(fontSize: 13, color: fg),
                ),
              ),
        ],
      ),
    );
    final Uint8List bytes = await doc.save();
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: _stripExt(note.title),
    );
  }

  static String _stripExt(String name) {
    final clean = name.trim();
    final dot = clean.lastIndexOf('.');
    if (dot > 0) return clean.substring(0, dot);
    return clean.isEmpty ? 'ibadia_document' : clean;
  }
}
