import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Parsed multi-sheet spreadsheet (XLSX or CSV).
class OfficeSpreadsheet {
  final List<OfficeSheet> sheets;
  final bool isXlsx;
  final Uint8List? originalBytes;

  const OfficeSpreadsheet({
    required this.sheets,
    required this.isXlsx,
    this.originalBytes,
  });
}

class OfficeSheet {
  final String name;
  final String xmlPath; // e.g. xl/worksheets/sheet1.xml (empty for CSV)
  final List<List<String>> rows;

  const OfficeSheet({
    required this.name,
    required this.xmlPath,
    required this.rows,
  });
}

class OfficeSlide {
  final int number;
  final String xmlPath; // e.g. ppt/slides/slide1.xml
  final String title;
  final String body;

  const OfficeSlide({
    required this.number,
    required this.xmlPath,
    required this.title,
    required this.body,
  });

  OfficeSlide copyWith({String? title, String? body}) {
    return OfficeSlide(
      number: number,
      xmlPath: xmlPath,
      title: title ?? this.title,
      body: body ?? this.body,
    );
  }
}

/// Pure-Dart reader/writer for CSV, XLSX, DOCX, and PPTX using `archive` + `xml`.
class OfficeZipCodec {
  OfficeZipCodec._();

  static Uint8List _readArchiveFileBytes(ArchiveFile f) {
    final dynamic content = f.content;
    if (content is Uint8List) return content;
    if (content is List<int>) return Uint8List.fromList(content);
    return Uint8List(0);
  }

  static ArchiveFile? _findFile(Archive archive, String path) {
    final target = path.replaceAll('\\', '/').toLowerCase();
    for (final f in archive.files) {
      if (f.isFile && f.name.replaceAll('\\', '/').toLowerCase() == target) {
        return f;
      }
    }
    return null;
  }

  static Uint8List _encodeArchive(Archive archive) {
    final dynamic encoded = ZipEncoder().encode(archive);
    if (encoded is List<int>) {
      return Uint8List.fromList(encoded);
    }
    return Uint8List(0);
  }

  static Archive _replaceFile(Archive src, String path, List<int> newBytes) {
    final next = Archive();
    final target = path.replaceAll('\\', '/').toLowerCase();
    bool replaced = false;
    for (final f in src.files) {
      if (!f.isFile) continue;
      if (f.name.replaceAll('\\', '/').toLowerCase() == target) {
        next.addFile(ArchiveFile(f.name, newBytes.length, newBytes));
        replaced = true;
      } else {
        final existing = _readArchiveFileBytes(f);
        next.addFile(ArchiveFile(f.name, existing.length, existing));
      }
    }
    if (!replaced) {
      next.addFile(ArchiveFile(path, newBytes.length, newBytes));
    }
    return next;
  }

  static String _escapeXml(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  // ----- CSV -----

  static OfficeSpreadsheet parseCsv(Uint8List bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final rows = <List<String>>[];
    final currentRow = <String>[];
    final buf = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          currentRow.add(buf.toString());
          buf.clear();
        } else if (ch == '\r') {
          if (i + 1 < text.length && text[i + 1] == '\n') i++;
          currentRow.add(buf.toString());
          buf.clear();
          rows.add(List<String>.from(currentRow));
          currentRow.clear();
        } else if (ch == '\n') {
          currentRow.add(buf.toString());
          buf.clear();
          rows.add(List<String>.from(currentRow));
          currentRow.clear();
        } else {
          buf.write(ch);
        }
      }
    }
    if (buf.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(buf.toString());
      rows.add(currentRow);
    }
    if (rows.isEmpty) rows.add(['']);
    return OfficeSpreadsheet(
      sheets: [OfficeSheet(name: 'Sheet 1', xmlPath: '', rows: rows)],
      isXlsx: false,
      originalBytes: bytes,
    );
  }

  static Uint8List encodeCsv(List<List<String>> rows) {
    final sb = StringBuffer();
    for (int r = 0; r < rows.length; r++) {
      final row = rows[r];
      for (int c = 0; c < row.length; c++) {
        if (c > 0) sb.write(',');
        final cell = row[c];
        if (cell.contains(',') ||
            cell.contains('"') ||
            cell.contains('\n') ||
            cell.contains('\r')) {
          sb.write('"');
          sb.write(cell.replaceAll('"', '""'));
          sb.write('"');
        } else {
          sb.write(cell);
        }
      }
      if (r < rows.length - 1) sb.writeln();
    }
    return Uint8List.fromList(utf8.encode(sb.toString()));
  }

  // ----- XLSX -----

  static int _colRefToIndex(String ref) {
    int col = 0;
    for (int i = 0; i < ref.length; i++) {
      final code = ref.codeUnitAt(i);
      if (code >= 65 && code <= 90) {
        col = col * 26 + (code - 64);
      } else if (code >= 97 && code <= 122) {
        col = col * 26 + (code - 96);
      } else {
        break;
      }
    }
    return (col - 1).clamp(0, 200);
  }

  static String _colIndexToLetters(int index) {
    int n = index + 1;
    final out = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      out.writeCharCode(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return out.toString().split('').reversed.join();
  }

  static OfficeSpreadsheet parseXlsx(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);

    // Load shared strings table
    final sharedStrings = <String>[];
    final sstFile = _findFile(archive, 'xl/sharedStrings.xml');
    if (sstFile != null) {
      try {
        final doc = XmlDocument.parse(
          utf8.decode(_readArchiveFileBytes(sstFile), allowMalformed: true),
        );
        for (final si in doc.findAllElements('si')) {
          final text = si.findAllElements('t').map((e) => e.innerText).join();
          sharedStrings.add(text);
        }
      } catch (_) {}
    }

    // Resolve sheet names & paths
    final sheetNames = <String>[];
    final sheetPaths = <String>[];
    final wbFile = _findFile(archive, 'xl/workbook.xml');
    if (wbFile != null) {
      try {
        final wbDoc = XmlDocument.parse(
          utf8.decode(_readArchiveFileBytes(wbFile), allowMalformed: true),
        );
        int idx = 1;
        for (final el in wbDoc.findAllElements('sheet')) {
          final n = el.getAttribute('name') ?? 'Sheet $idx';
          sheetNames.add(n);
          sheetPaths.add('xl/worksheets/sheet$idx.xml');
          idx++;
        }
      } catch (_) {}
    }
    if (sheetPaths.isEmpty) {
      final discovered = archive.files
          .where(
            (f) =>
                f.isFile &&
                f.name.toLowerCase().startsWith('xl/worksheets/sheet') &&
                f.name.toLowerCase().endsWith('.xml'),
          )
          .map((f) => f.name)
          .toList()
        ..sort();
      for (int i = 0; i < discovered.length; i++) {
        sheetNames.add('Sheet ${i + 1}');
        sheetPaths.add(discovered[i]);
      }
    }

    final sheets = <OfficeSheet>[];
    for (int s = 0; s < sheetPaths.length; s++) {
      final xmlPath = sheetPaths[s];
      final file = _findFile(archive, xmlPath);
      final rows = <List<String>>[];
      if (file != null) {
        try {
          final doc = XmlDocument.parse(
            utf8.decode(_readArchiveFileBytes(file), allowMalformed: true),
          );
          int maxCols = 1;
          for (final rowEl in doc.findAllElements('row')) {
            final rowIdxAttr = int.tryParse(rowEl.getAttribute('r') ?? '');
            final targetIdx = rowIdxAttr != null ? rowIdxAttr - 1 : rows.length;
            while (rows.length < targetIdx) {
              rows.add([]);
            }
            final rowCells = <String>[];
            for (final c in rowEl.findElements('c')) {
              final ref = c.getAttribute('r') ?? '';
              final colIdx = ref.isNotEmpty ? _colRefToIndex(ref) : rowCells.length;
              while (rowCells.length <= colIdx) {
                rowCells.add('');
              }
              final type = c.getAttribute('t') ?? '';
              String value = '';
              if (type == 's') {
                final v = c.getElement('v')?.innerText ?? '';
                final sIdx = int.tryParse(v);
                if (sIdx != null && sIdx >= 0 && sIdx < sharedStrings.length) {
                  value = sharedStrings[sIdx];
                }
              } else if (type == 'inlineStr') {
                value = c
                    .findAllElements('t')
                    .map((e) => e.innerText)
                    .join();
              } else if (type == 'b') {
                value = c.getElement('v')?.innerText == '1' ? 'TRUE' : 'FALSE';
              } else {
                value = c.getElement('v')?.innerText ?? '';
              }
              rowCells[colIdx] = value;
              if (colIdx + 1 > maxCols) maxCols = colIdx + 1;
            }
            rows.add(rowCells);
          }
          for (final r in rows) {
            while (r.length < maxCols) {
              r.add('');
            }
          }
        } catch (_) {}
      }
      if (rows.isEmpty) rows.add(['', '', '']);
      sheets.add(
        OfficeSheet(
          name: s < sheetNames.length ? sheetNames[s] : 'Sheet ${s + 1}',
          xmlPath: xmlPath,
          rows: rows,
        ),
      );
    }

    if (sheets.isEmpty) {
      sheets.add(
        const OfficeSheet(
          name: 'Sheet 1',
          xmlPath: 'xl/worksheets/sheet1.xml',
          rows: [
            ['', '', ''],
          ],
        ),
      );
    }

    return OfficeSpreadsheet(
      sheets: sheets,
      isXlsx: true,
      originalBytes: bytes,
    );
  }

  /// Writes edited rows back into the original XLSX archive using inline strings
  /// (universally supported by Excel, Google Sheets, LibreOffice, and WPS).
  static Uint8List encodeXlsx(OfficeSpreadsheet book) {
    final baseBytes = book.originalBytes;
    if (baseBytes == null || baseBytes.isEmpty) {
      return encodeCsv(book.sheets.isNotEmpty ? book.sheets.first.rows : const []);
    }
    Archive archive = ZipDecoder().decodeBytes(baseBytes);
    for (final sheet in book.sheets) {
      if (sheet.xmlPath.isEmpty) continue;
      final sb = StringBuffer()
        ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
        ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
        ..write('<sheetData>');
      for (int r = 0; r < sheet.rows.length; r++) {
        final row = sheet.rows[r];
        sb.write('<row r="${r + 1}">');
        for (int c = 0; c < row.length; c++) {
          final val = row[c];
          if (val.isEmpty) continue;
          final cellRef = '${_colIndexToLetters(c)}${r + 1}';
          final numVal = num.tryParse(val);
          if (numVal != null && !val.startsWith('0')) {
            sb.write('<c r="$cellRef"><v>${_escapeXml(val)}</v></c>');
          } else {
            sb.write(
              '<c r="$cellRef" t="inlineStr"><is><t xml:space="preserve">${_escapeXml(val)}</t></is></c>',
            );
          }
        }
        sb.write('</row>');
      }
      sb.write('</sheetData></worksheet>');
      archive = _replaceFile(archive, sheet.xmlPath, utf8.encode(sb.toString()));
    }
    return _encodeArchive(archive);
  }

  // ----- DOCX -----

  static String readDocxText(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final docFile = _findFile(archive, 'word/document.xml');
    if (docFile == null) return '';
    final doc = XmlDocument.parse(
      utf8.decode(_readArchiveFileBytes(docFile), allowMalformed: true),
    );
    final paragraphs = <String>[];
    for (final p in doc.findAllElements('w:p')) {
      final sb = StringBuffer();
      for (final node in p.descendants) {
        if (node is XmlElement) {
          if (node.name.qualified == 'w:t') {
            sb.write(node.innerText);
          } else if (node.name.qualified == 'w:tab') {
            sb.write('\t');
          } else if (node.name.qualified == 'w:br') {
            sb.write('\n');
          }
        }
      }
      paragraphs.add(sb.toString());
    }
    return paragraphs.join('\n');
  }

  static Uint8List writeDocxText(Uint8List originalBytes, String newText) {
    final archive = ZipDecoder().decodeBytes(originalBytes);
    final lines = newText.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final sb = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>',
      );
    for (final line in lines) {
      sb.write('<w:p><w:r><w:t xml:space="preserve">');
      sb.write(_escapeXml(line));
      sb.write('</w:t></w:r></w:p>');
    }
    sb.write('<w:sectPr/></w:body></w:document>');
    final updated = _replaceFile(
      archive,
      'word/document.xml',
      utf8.encode(sb.toString()),
    );
    return _encodeArchive(updated);
  }

  // ----- PPTX -----

  static List<OfficeSlide> readPptxSlides(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final slideFiles = archive.files
        .where((f) {
          if (!f.isFile) return false;
          final lower = f.name.replaceAll('\\', '/').toLowerCase();
          return RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(lower);
        })
        .toList();

    slideFiles.sort((a, b) {
      final na = int.tryParse(
            RegExp(r'slide(\d+)\.xml', caseSensitive: false)
                    .firstMatch(a.name)
                    ?.group(1) ??
                '0',
          ) ??
          0;
      final nb = int.tryParse(
            RegExp(r'slide(\d+)\.xml', caseSensitive: false)
                    .firstMatch(b.name)
                    ?.group(1) ??
                '0',
          ) ??
          0;
      return na.compareTo(nb);
    });

    final slides = <OfficeSlide>[];
    for (int i = 0; i < slideFiles.length; i++) {
      final f = slideFiles[i];
      try {
        final doc = XmlDocument.parse(
          utf8.decode(_readArchiveFileBytes(f), allowMalformed: true),
        );
        final paragraphs = <String>[];
        for (final p in doc.findAllElements('a:p')) {
          final text = p
              .findAllElements('a:t')
              .map((t) => t.innerText)
              .join()
              .trim();
          if (text.isNotEmpty) paragraphs.add(text);
        }
        final title = paragraphs.isNotEmpty ? paragraphs.first : 'Slide ${i + 1}';
        final body = paragraphs.length > 1 ? paragraphs.sublist(1).join('\n') : '';
        slides.add(
          OfficeSlide(
            number: i + 1,
            xmlPath: f.name,
            title: title,
            body: body,
          ),
        );
      } catch (_) {
        slides.add(
          OfficeSlide(
            number: i + 1,
            xmlPath: f.name,
            title: 'Slide ${i + 1}',
            body: '',
          ),
        );
      }
    }
    return slides;
  }

  static Uint8List writePptxSlides(
    Uint8List originalBytes,
    List<OfficeSlide> editedSlides,
  ) {
    Archive archive = ZipDecoder().decodeBytes(originalBytes);
    for (final slide in editedSlides) {
      final file = _findFile(archive, slide.xmlPath);
      if (file == null) continue;
      final doc = XmlDocument.parse(
        utf8.decode(_readArchiveFileBytes(file), allowMalformed: true),
      );
      final paragraphs = doc.findAllElements('a:p').toList();
      final lines = <String>[
        slide.title,
        ...slide.body.split('\n'),
      ];
      if (paragraphs.isNotEmpty) {
        // Update text nodes in order cleanly while keeping slide shapes/design intact.
        for (int i = 0; i < paragraphs.length; i++) {
          final p = paragraphs[i];
          final tNodes = p.findAllElements('a:t').toList();
          if (tNodes.isEmpty) continue;
          final targetText = i < lines.length
              ? lines[i]
              : (i == paragraphs.length - 1 && lines.length > paragraphs.length
                  ? lines.sublist(i).join(' ')
                  : '');
          tNodes.first.innerText = targetText;
          for (int k = 1; k < tNodes.length; k++) {
            tNodes[k].innerText = '';
          }
        }
        archive = _replaceFile(
          archive,
          slide.xmlPath,
          utf8.encode(doc.toXmlString()),
        );
      }
    }
    return _encodeArchive(archive);
  }
}
