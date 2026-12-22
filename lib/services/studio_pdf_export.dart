import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'export_service.dart';
import 'office_zip_codec.dart';
import 'whiteboard_storage_service.dart';

/// Shared PDF exporter for AnyFile Studio modules (Word, Excel, PPT, Whiteboard).
/// Saves straight into `Download/Ibadia` on Android or triggers browser download on Web.
class StudioPdfExport {
  StudioPdfExport._();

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
