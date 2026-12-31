import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart'
    show
        Alignment,
        Canvas,
        Color,
        FontStyle,
        FontWeight,
        LinearGradient,
        Offset,
        Paint,
        PaintingStyle,
        Path,
        RRect,
        Radius,
        Rect,
        TextAlign,
        TextDecoration,
        TextDirection,
        TextPainter,
        TextScaler,
        TextSpan,
        TextStyle;
import 'package:flutter/services.dart' show rootBundle;
import '../core/config/ibadia_folders.dart';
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
      subfolder: IbadiaFolders.anyfile,
    );
  }

  /// Renders a single [PptxSlideModel] via offscreen Canvas at high resolution,
  /// honoring gradient/image backgrounds, shapes, bullets, RTL, image crops (`a:srcRect`),
  /// rotation, horizontal/vertical flips, opacity, tables, hidden layers, and slide numbers.
  static Future<Uint8List> renderPptxSlidePngBytes({
    required OoxmlPptxDeck deck,
    required int slideIndex,
    int targetWidthPx = 1920,
    bool includeSlideNumberFooter = true,
    Set<String>? hiddenLayerIds,
  }) async {
    final s = deck.slides[slideIndex];
    final slideW = deck.slideWidthPt > 0 ? deck.slideWidthPt : 720.0;
    final slideH = deck.slideHeightPt > 0 ? deck.slideHeightPt : 405.0;
    final scale = (targetWidthPx / slideW).clamp(1.5, 3.5);
    final pxW = (slideW * scale).round();
    final pxH = (slideH * scale).round();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(scale, scale);

    // 1. Background fill / gradient / image
    final bgRect = Rect.fromLTWH(0, 0, slideW, slideH);
    if (s.bgGradientEnd != null) {
      final gradPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(s.bgColor), Color(s.bgGradientEnd!)],
        ).createShader(bgRect);
      canvas.drawRect(bgRect, gradPaint);
    } else {
      canvas.drawRect(bgRect, Paint()..color = Color(s.bgColor));
    }

    if (s.bgImageBytes != null && s.bgImageBytes!.isNotEmpty) {
      final bgImg = await _decodeUiImage(s.bgImageBytes!);
      if (bgImg != null) {
        try {
          _drawImageCover(canvas, bgImg, bgRect);
        } finally {
          bgImg.dispose();
        }
      }
    }

    bool slideAlreadyHasNumberEl = false;

    // 2. Slide elements in Z-order
    for (final el in s.elements) {
      final layerKey = 'ppt_${s.sldId}_${el.id}';
      if (hiddenLayerIds != null && hiddenLayerIds.contains(layerKey)) {
        continue;
      }
      if (el.isSlideNumber) slideAlreadyHasNumberEl = true;

      final w = math.max(8.0, el.widthPt);
      final h = math.max(8.0, el.heightPt);
      final cx = el.xPt + w / 2.0;
      final cy = el.yPt + h / 2.0;
      final opacity = el.opacity.clamp(0.05, 1.0);

      canvas.save();
      canvas.translate(cx, cy);
      if (el.rotationDeg.abs() > 0.01) {
        canvas.rotate(el.rotationDeg * math.pi / 180.0);
      }
      if (el.flipH || el.flipV) {
        canvas.scale(el.flipH ? -1.0 : 1.0, el.flipV ? -1.0 : 1.0);
      }
      canvas.translate(-w / 2.0, -h / 2.0);

      if (opacity < 0.995) {
        canvas.saveLayer(
          Rect.fromLTWH(-4, -4, w + 8, h + 8),
          Paint()..color = Color.fromRGBO(255, 255, 255, opacity),
        );
      }

      if (el is PptxTextElement) {
        _paintPptxTextOrShape(canvas, el, w, h, slideIndex + 1);
      } else if (el is PptxImageElement) {
        final img = await _decodeUiImage(el.bytes);
        if (img != null) {
          try {
            final iw = img.width.toDouble();
            final ih = img.height.toDouble();
            final vw = (1.0 - el.cropL - el.cropR).clamp(0.05, 1.0);
            final vh = (1.0 - el.cropT - el.cropB).clamp(0.05, 1.0);
            final srcRect = Rect.fromLTWH(
              iw * el.cropL,
              ih * el.cropT,
              iw * vw,
              ih * vh,
            );
            canvas.drawImageRect(
              img,
              srcRect,
              Rect.fromLTWH(0, 0, w, h),
              Paint()..filterQuality = ui.FilterQuality.high,
            );
          } finally {
            img.dispose();
          }
        }
      } else if (el is PptxTableElement) {
        _paintPptxTable(canvas, el, w, h);
      }

      if (opacity < 0.995) {
        canvas.restore();
      }
      canvas.restore();
    }

    // 3. Optional crisp slide number footer badge (e.g. "1 / 12")
    if ((includeSlideNumberFooter || s.showSlideNumber) && !slideAlreadyHasNumberEl) {
      final label = '${slideIndex + 1} / ${deck.slides.length}';
      final darkBg = _isDarkArgb(s.bgColor);
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: darkBg ? const Color(0xE6FFFFFF) : const Color(0xCC1E293B),
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
      )..layout();
      const padX = 7.0;
      const padY = 3.0;
      final pillW = tp.width + padX * 2;
      final pillH = tp.height + padY * 2;
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(slideW - pillW - 12, slideH - pillH - 8, pillW, pillH),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        pillRect,
        Paint()
          ..color = darkBg ? const Color(0x55000000) : const Color(0xCCFFFFFF),
      );
      tp.paint(canvas, Offset(slideW - pillW - 12 + padX, slideH - pillH - 8 + padY));
      tp.dispose();
    }

    final picture = recorder.endRecording();
    final uiImg = await picture.toImage(pxW, pxH);
    picture.dispose();
    try {
      final byteData = await uiImg.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw Exception('Failed to encode slide PNG');
      }
      return byteData.buffer.asUint8List();
    } finally {
      uiImg.dispose();
    }
  }

  static Future<ui.Image?> _decodeUiImage(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  static void _drawImageCover(Canvas canvas, ui.Image img, Rect dst) {
    final iw = img.width.toDouble();
    final ih = img.height.toDouble();
    if (iw <= 0 || ih <= 0) return;
    final srcRatio = iw / ih;
    final dstRatio = dst.width / dst.height;
    Rect src;
    if (srcRatio > dstRatio) {
      final cropW = ih * dstRatio;
      src = Rect.fromLTWH((iw - cropW) / 2.0, 0, cropW, ih);
    } else {
      final cropH = iw / dstRatio;
      src = Rect.fromLTWH(0, (ih - cropH) / 2.0, iw, cropH);
    }
    canvas.drawImageRect(
      img,
      src,
      dst,
      Paint()..filterQuality = ui.FilterQuality.high,
    );
  }

  static bool _isDarkArgb(int argb) {
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    return (0.299 * r + 0.587 * g + 0.114 * b) < 128;
  }

  static void _paintPptxTextOrShape(
    Canvas canvas,
    PptxTextElement el,
    double w,
    double h,
    int slideNum,
  ) {
    final fill = el.fillColor != null ? (Paint()..color = Color(el.fillColor!)) : null;
    final stroke = el.strokeColor != null
        ? (Paint()
          ..color = Color(el.strokeColor!)
          ..style = PaintingStyle.stroke
          ..strokeWidth = el.strokeWidthPt.clamp(0.6, 6.0))
        : null;
    final rect = Rect.fromLTWH(0, 0, w, h);

    if (el.shapeType == PptxShapeType.triangle) {
      final path = Path()
        ..moveTo(w / 2, 0)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      if (fill != null) canvas.drawPath(path, fill);
      if (stroke != null) canvas.drawPath(path, stroke);
    } else if (el.shapeType == PptxShapeType.arrow) {
      final path = Path()
        ..moveTo(0, h * 0.25)
        ..lineTo(w * 0.65, h * 0.25)
        ..lineTo(w * 0.65, 0)
        ..lineTo(w, h / 2)
        ..lineTo(w * 0.65, h)
        ..lineTo(w * 0.65, h * 0.75)
        ..lineTo(0, h * 0.75)
        ..close();
      if (fill != null) canvas.drawPath(path, fill);
      if (stroke != null) canvas.drawPath(path, stroke);
    } else if (el.shapeType == PptxShapeType.line) {
      canvas.drawLine(
        Offset(0, h / 2),
        Offset(w, h / 2),
        Paint()
          ..color = Color(el.strokeColor ?? el.textColor)
          ..strokeWidth = el.strokeWidthPt.clamp(1.0, 6.0),
      );
      return;
    } else if (el.shapeType == PptxShapeType.ellipse) {
      if (fill != null) canvas.drawOval(rect, fill);
      if (stroke != null) canvas.drawOval(rect, stroke);
    } else if (el.shapeType == PptxShapeType.roundRect) {
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(10));
      if (fill != null) canvas.drawRRect(rrect, fill);
      if (stroke != null) canvas.drawRRect(rrect, stroke);
    } else {
      if (fill != null) canvas.drawRect(rect, fill);
      if (stroke != null) canvas.drawRect(rect, stroke);
    }

    final rawText = el.isSlideNumber ? '$slideNum' : el.text;
    final displayText = el.bullets && rawText.isNotEmpty
        ? rawText.split('\n').map((l) => l.trim().isEmpty ? '' : '• $l').join('\n')
        : rawText;
    if (displayText.isEmpty) return;

    final tAlign = el.align == 'center'
        ? TextAlign.center
        : (el.align == 'right' ? TextAlign.right : TextAlign.left);
    final tp = TextPainter(
      text: TextSpan(
        text: displayText,
        style: TextStyle(
          fontSize: el.fontSizePt.clamp(7.0, 96.0),
          fontWeight: el.bold ? FontWeight.w700 : FontWeight.w400,
          fontStyle: el.italic ? FontStyle.italic : FontStyle.normal,
          decoration: el.underline ? TextDecoration.underline : TextDecoration.none,
          color: Color(el.textColor),
          height: 1.2,
        ),
      ),
      textAlign: tAlign,
      textDirection: el.rtl ? TextDirection.rtl : TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout(minWidth: math.max(1.0, w - 8.0), maxWidth: math.max(1.0, w - 8.0));

    final dy = el.shapeType != PptxShapeType.none && el.align == 'center'
        ? math.max(2.0, (h - tp.height) / 2.0)
        : 2.0;
    tp.paint(canvas, Offset(4.0, dy));
    tp.dispose();
  }

  static void _paintPptxTable(
    Canvas canvas,
    PptxTableElement el,
    double w,
    double h,
  ) {
    final rowCount = el.rows.length;
    if (rowCount == 0) return;
    final colCount = el.rows.first.length;
    if (colCount == 0) return;
    final rowH = h / rowCount;
    final colW = w / colCount;
    final borderPaint = Paint()
      ..color = const Color(0xFF94A3B8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    for (int r = 0; r < rowCount; r++) {
      for (int c = 0; c < el.rows[r].length; c++) {
        final cell = el.rows[r][c];
        final cellRect = Rect.fromLTWH(c * colW, r * rowH, colW, rowH);
        canvas.drawRect(
          cellRect,
          Paint()..color = Color(cell.bgColor ?? 0xE6FFFFFF),
        );
        canvas.drawRect(cellRect, borderPaint);
        if (cell.text.isNotEmpty) {
          final tp = TextPainter(
            text: TextSpan(
              text: cell.text,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: cell.bold ? FontWeight.w700 : FontWeight.w400,
                color: Color(cell.textColor),
              ),
            ),
            textDirection: TextDirection.ltr,
            textScaler: TextScaler.noScaling,
            maxLines: 3,
          )..layout(maxWidth: math.max(4.0, colW - 8.0));
          tp.paint(canvas, Offset(c * colW + 4, r * rowH + 4));
          tp.dispose();
        }
      }
    }
  }

  /// High-fidelity PDF export for an [OoxmlPptxDeck] saved into `Download/Ibadia/<DeckName>/`.
  static Future<bool> exportPptxDeck({
    required String title,
    required OoxmlPptxDeck deck,
    bool includeSlideNumbers = true,
    Set<String>? hiddenLayerIds,
    void Function(int done, int total)? onProgress,
  }) async {
    final cleanBase = _stripExt(title);
    final doc = pw.Document(title: cleanBase, creator: 'Ibadia Studio');
    final format = PdfPageFormat(deck.slideWidthPt, deck.slideHeightPt, marginAll: 0);

    for (int i = 0; i < deck.slides.length; i++) {
      final png = await renderPptxSlidePngBytes(
        deck: deck,
        slideIndex: i,
        targetWidthPx: 1800,
        includeSlideNumberFooter: includeSlideNumbers,
        hiddenLayerIds: hiddenLayerIds,
      );
      doc.addPage(
        pw.Page(
          pageFormat: format,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
        ),
      );
      onProgress?.call(i + 1, deck.slides.length);
    }

    final Uint8List bytes = await doc.save();
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: cleanBase,
      subfolder: IbadiaFolders.nested(IbadiaFolders.anyfile, cleanBase),
    );
  }

  /// Exports one or all slides as numbered PNG images inside `Download/Ibadia/<DeckName>/`.
  static Future<bool> exportPptxSlidesAsPng({
    required String title,
    required OoxmlPptxDeck deck,
    List<int>? slideIndices,
    bool includeSlideNumbers = true,
    Set<String>? hiddenLayerIds,
    void Function(int done, int total)? onProgress,
  }) async {
    final cleanBase = _stripExt(title);
    final indices = (slideIndices != null && slideIndices.isNotEmpty)
        ? slideIndices
        : List<int>.generate(deck.slides.length, (i) => i);
    final pages = <Uint8List>[];
    final names = <String>[];
    for (int k = 0; k < indices.length; k++) {
      final idx = indices[k].clamp(0, deck.slides.length - 1);
      final png = await renderPptxSlidePngBytes(
        deck: deck,
        slideIndex: idx,
        targetWidthPx: 1920,
        includeSlideNumberFooter: includeSlideNumbers,
        hiddenLayerIds: hiddenLayerIds,
      );
      pages.add(png);
      final numStr = (idx + 1).toString().padLeft(2, '0');
      names.add('${cleanBase}_Slide_$numStr');
      onProgress?.call(k + 1, indices.length);
    }
    return ExportService.savePngPages(
      pages: pages,
      baseName: cleanBase,
      subfolder: IbadiaFolders.nested(IbadiaFolders.anyfile, cleanBase),
      customBaseNames: names,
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
      subfolder: IbadiaFolders.anyfile,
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
      subfolder: IbadiaFolders.anyfile,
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
      subfolder: IbadiaFolders.anyfile,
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
      subfolder: IbadiaFolders.whiteboard,
    );
  }

  static String _stripExt(String name) {
    final clean = name.trim();
    final dot = clean.lastIndexOf('.');
    if (dot > 0) return clean.substring(0, dot);
    return clean.isEmpty ? 'ibadia_document' : clean;
  }
}
