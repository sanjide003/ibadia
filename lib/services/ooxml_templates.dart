import 'dart:convert';
import 'dart:typed_data';

import 'ooxml_vault.dart';

enum OfficeTemplateKind { excel, word, ppt }

class OfficeTemplateSpec {
  final String id;
  final OfficeTemplateKind kind;
  final String title;
  final String subtitle;
  final String defaultFileName;
  final Uint8List Function() buildBytes;

  const OfficeTemplateSpec({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.defaultFileName,
    required this.buildBytes,
  });
}

/// Pure-Dart generator for valid, standards-compliant blank & starter-template
/// `.xlsx`, `.docx`, and `.pptx` OpenXML files that open cleanly in Microsoft
/// Office, LibreOffice, Google Workspace, and Ibadia's offline Studios.
class OoxmlTemplates {
  OoxmlTemplates._();

  static List<OfficeTemplateSpec> forKind(OfficeTemplateKind kind) {
    switch (kind) {
      case OfficeTemplateKind.excel:
        return excelTemplates;
      case OfficeTemplateKind.word:
        return wordTemplates;
      case OfficeTemplateKind.ppt:
        return pptTemplates;
    }
  }

  static final List<OfficeTemplateSpec> excelTemplates = [
    OfficeTemplateSpec(
      id: 'xl_blank',
      kind: OfficeTemplateKind.excel,
      title: 'Blank Workbook',
      subtitle: 'Empty spreadsheet with clean grid',
      defaultFileName: 'Workbook.xlsx',
      buildBytes: () => buildXlsx(
        sheetName: 'Sheet1',
        rows: [
          ['', '', '', ''],
          ['', '', '', ''],
        ],
      ),
    ),
    OfficeTemplateSpec(
      id: 'xl_gradebook',
      kind: OfficeTemplateKind.excel,
      title: 'Student Gradebook',
      subtitle: 'Live total & average formulas',
      defaultFileName: 'Gradebook.xlsx',
      buildBytes: () => buildXlsx(
        sheetName: 'Grades',
        headerStyle: true,
        rows: [
          ['Student Name', 'Quran', 'Arabic', 'Math', 'Total', 'Average'],
          ['Amina K.', '48', '45', '47', '=SUM(B2:D2)', '=AVERAGE(B2:D2)'],
          ['Fathima S.', '46', '49', '44', '=SUM(B3:D3)', '=AVERAGE(B3:D3)'],
          ['Zaid M.', '44', '42', '48', '=SUM(B4:D4)', '=AVERAGE(B4:D4)'],
          ['Class Average', '=AVERAGE(B2:B4)', '=AVERAGE(C2:C4)', '=AVERAGE(D2:D4)', '=AVERAGE(E2:E4)', '=AVERAGE(F2:F4)'],
        ],
        colWidths: [22, 12, 12, 12, 12, 13],
      ),
    ),
    OfficeTemplateSpec(
      id: 'xl_attendance',
      kind: OfficeTemplateKind.excel,
      title: 'Attendance Register',
      subtitle: 'Daily P/A tracking with totals',
      defaultFileName: 'Attendance.xlsx',
      buildBytes: () => buildXlsx(
        sheetName: 'Attendance',
        headerStyle: true,
        rows: [
          ['Roll No', 'Student', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Present'],
          ['1', 'Student A', 'P', 'P', 'P', 'A', 'P', '=COUNTIF(C2:G2,"P")'],
          ['2', 'Student B', 'P', 'P', 'P', 'P', 'P', '=COUNTIF(C3:G3,"P")'],
          ['3', 'Student C', 'A', 'P', 'P', 'P', 'P', '=COUNTIF(C4:G4,"P")'],
        ],
        colWidths: [10, 22, 8, 8, 8, 8, 8, 12],
      ),
    ),
    OfficeTemplateSpec(
      id: 'xl_ledger',
      kind: OfficeTemplateKind.excel,
      title: 'Monthly Ledger',
      subtitle: 'Income, expense & balance sheet',
      defaultFileName: 'Monthly_Ledger.xlsx',
      buildBytes: () => buildXlsx(
        sheetName: 'Ledger',
        headerStyle: true,
        rows: [
          ['Date', 'Category', 'Description', 'Income', 'Expense', 'Balance'],
          ['2026-01-01', 'Opening', 'Opening Balance', '10000', '0', '=D2-E2'],
          ['2026-01-05', 'Supplies', 'Books & Notebooks', '0', '1250', '=F2+D3-E3'],
          ['2026-01-12', 'Fees', 'Collection', '3500', '0', '=F3+D4-E4'],
          ['Totals', '', '', '=SUM(D2:D4)', '=SUM(E2:E4)', '=D5-E5'],
        ],
        colWidths: [14, 15, 24, 13, 13, 14],
      ),
    ),
    OfficeTemplateSpec(
      id: 'xl_invoice',
      kind: OfficeTemplateKind.excel,
      title: 'Simple Invoice',
      subtitle: 'Itemized qty, price & grand total',
      defaultFileName: 'Invoice.xlsx',
      buildBytes: () => buildXlsx(
        sheetName: 'Invoice',
        headerStyle: true,
        rows: [
          ['Item', 'Quantity', 'Unit Price', 'Line Total'],
          ['Study Pack', '2', '350', '=B2*C2'],
          ['Workbook Set', '5', '120', '=B3*C3'],
          ['', '', 'Grand Total', '=SUM(D2:D3)'],
        ],
        colWidths: [24, 12, 14, 15],
      ),
    ),
  ];

  static final List<OfficeTemplateSpec> wordTemplates = [
    OfficeTemplateSpec(
      id: 'wd_blank',
      kind: OfficeTemplateKind.word,
      title: 'Blank Document',
      subtitle: 'Clean A4 document ready to write',
      defaultFileName: 'Document.docx',
      buildBytes: () => buildDocx(paragraphs: const [('', 'Normal')]),
    ),
    OfficeTemplateSpec(
      id: 'wd_letter',
      kind: OfficeTemplateKind.word,
      title: 'Formal Letter',
      subtitle: 'Sender header, subject & signature',
      defaultFileName: 'Formal_Letter.docx',
      buildBytes: () => buildDocx(
        paragraphs: const [
          ('Date: 2026-01-15', 'Normal'),
          ('To,', 'Normal'),
          ('The Principal / Coordinator', 'Heading2'),
          ('Subject: Formal Request', 'Heading1'),
          ('Respected Sir / Madam,', 'Normal'),
          ('I am writing to respectfully submit this request for your kind consideration and approval.', 'Normal'),
          ('Thank you for your continued guidance and support.', 'Normal'),
          ('Yours faithfully,', 'Normal'),
          ('[Your Name]', 'Heading2'),
        ],
      ),
    ),
    OfficeTemplateSpec(
      id: 'wd_minutes',
      kind: OfficeTemplateKind.word,
      title: 'Meeting Minutes',
      subtitle: 'Agenda, decisions & action items',
      defaultFileName: 'Meeting_Minutes.docx',
      buildBytes: () => buildDocx(
        paragraphs: const [
          ('Meeting Minutes', 'Title'),
          ('Date & Venue', 'Heading2'),
          ('Attendees: [Add names here]', 'Normal'),
          ('Agenda', 'Heading1'),
          ('• Review previous action items', 'Bullet'),
          ('• Upcoming schedule and planning', 'Bullet'),
          ('Key Decisions', 'Heading1'),
          ('1. Record confirmed decisions clearly.', 'Numbered'),
          ('2. Assign owner and due date for each task.', 'Numbered'),
        ],
      ),
    ),
    OfficeTemplateSpec(
      id: 'wd_lesson',
      kind: OfficeTemplateKind.word,
      title: 'Lesson Plan',
      subtitle: 'Objectives, activities & summary',
      defaultFileName: 'Lesson_Plan.docx',
      buildBytes: () => buildDocx(
        paragraphs: const [
          ('Lesson Plan', 'Title'),
          ('Learning Objectives', 'Heading1'),
          ('• Understand the core concept with examples', 'Bullet'),
          ('• Practice guided exercises in class', 'Bullet'),
          ('Key Activities', 'Heading1'),
          ('1. Warm-up recap (5 mins)', 'Numbered'),
          ('2. Direct explanation & board examples (20 mins)', 'Numbered'),
          ('3. Student practice & reflection (15 mins)', 'Numbered'),
          ('Homework & Assessment', 'Heading2'),
          ('Assign short review questions for next session.', 'Normal'),
        ],
      ),
    ),
    OfficeTemplateSpec(
      id: 'wd_notice',
      kind: OfficeTemplateKind.word,
      title: 'Notice / Circular',
      subtitle: 'Clear announcement layout',
      defaultFileName: 'Notice.docx',
      buildBytes: () => buildDocx(
        paragraphs: const [
          ('OFFICIAL NOTICE', 'Title'),
          ('All students and staff are hereby informed about the upcoming schedule update.', 'Normal'),
          ('Important Details', 'Heading2'),
          ('• Date: [Insert date]', 'Bullet'),
          ('• Time: [Insert time]', 'Bullet'),
          ('• Venue: [Insert venue]', 'Bullet'),
          ('Please ensure timely attendance.', 'Normal'),
        ],
      ),
    ),
  ];

  static final List<OfficeTemplateSpec> pptTemplates = [
    OfficeTemplateSpec(
      id: 'pt_blank',
      kind: OfficeTemplateKind.ppt,
      title: 'Blank 16:9 Deck',
      subtitle: 'Clean widescreen starter slide',
      defaultFileName: 'Presentation.pptx',
      buildBytes: () => buildPptx(
        slides: const [
          (title: 'Presentation Title', body: 'Subtitle or presenter name', bgHex: 'FFFFFF', accentHex: 'C2410C', fgHex: '111827'),
        ],
      ),
    ),
    OfficeTemplateSpec(
      id: 'pt_lesson',
      kind: OfficeTemplateKind.ppt,
      title: 'Classroom Lesson',
      subtitle: '4 structured slides for teaching',
      defaultFileName: 'Lesson_Deck.pptx',
      buildBytes: () => buildPptx(
        slides: const [
          (title: 'Today’s Lesson', body: 'Subject · Grade · Date', bgHex: '064E3B', accentHex: '34D399', fgHex: 'FFFFFF'),
          (title: 'Learning Objectives', body: '• Understand the key idea\n• Apply it to real examples\n• Practice with a short check', bgHex: 'FFFFFF', accentHex: '047857', fgHex: '111827'),
          (title: 'Core Explanation', body: 'Add your main points, definitions, or verse/text notes here.', bgHex: 'FFFFFF', accentHex: '047857', fgHex: '111827'),
          (title: 'Summary & Q&A', body: '• Key takeaway 1\n• Key takeaway 2\n• Homework reminder', bgHex: '0F172A', accentHex: '38BDF8', fgHex: 'FFFFFF'),
        ],
      ),
    ),
    OfficeTemplateSpec(
      id: 'pt_seminar',
      kind: OfficeTemplateKind.ppt,
      title: 'Seminar Presentation',
      subtitle: 'Executive dark & light deck',
      defaultFileName: 'Seminar.pptx',
      buildBytes: () => buildPptx(
        slides: const [
          (title: 'Seminar Topic', body: 'Presenter Name · Institution', bgHex: '0F172A', accentHex: 'F97316', fgHex: 'FFFFFF'),
          (title: 'Overview', body: '• Context and motivation\n• Core approach\n• Key outcomes', bgHex: 'FFFFFF', accentHex: 'C2410C', fgHex: '111827'),
          (title: 'Conclusion', body: 'Thank you for listening. Questions are welcome.', bgHex: '0F172A', accentHex: 'F97316', fgHex: 'FFFFFF'),
        ],
      ),
    ),
    OfficeTemplateSpec(
      id: 'pt_event',
      kind: OfficeTemplateKind.ppt,
      title: 'Event Announcement',
      subtitle: 'Bold invite & schedule slides',
      defaultFileName: 'Event_Notice.pptx',
      buildBytes: () => buildPptx(
        slides: const [
          (title: 'Special Program Invitation', body: 'Date · Time · Venue', bgHex: 'FEF3C7', accentHex: 'B45309', fgHex: '451A03'),
          (title: 'Program Highlights', body: '• Opening session\n• Keynote address\n• Closing prayer & refreshments', bgHex: 'FFFFFF', accentHex: 'B45309', fgHex: '111827'),
        ],
      ),
    ),
  ];

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _colLetters(int index) {
    int n = index + 1;
    final buf = StringBuffer();
    while (n > 0) {
      buf.writeCharCode(65 + ((n - 1) % 26));
      n = (n - 1) ~/ 26;
    }
    return buf.toString().split('').reversed.join();
  }

  /// Generates a clean, valid `.xlsx` workbook archive.
  static Uint8List buildXlsx({
    required String sheetName,
    required List<List<String>> rows,
    bool headerStyle = false,
    List<double>? colWidths,
  }) {
    final vault = OoxmlVault.empty();

    vault.writeBytes(
      '[Content_Types].xml',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '<Override PartName="/xl/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>'
        '</Types>',
      ),
    );

    vault.writeBytes(
      '_rels/.rels',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
      ),
    );

    vault.writeBytes(
      'xl/workbook.xml',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="${_esc(sheetName)}" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>',
      ),
    );

    vault.writeBytes(
      'xl/_rels/workbook.xml.rels',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>'
        '</Relationships>',
      ),
    );

    vault.writeBytes('xl/theme/theme1.xml', _utf8(_defaultThemeXml));

    // styleId 0 = default, styleId 1 = emerald bold header with white text
    vault.writeBytes(
      'xl/styles.xml',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<fonts count="2">'
        '<font><sz val="11"/><name val="Calibri"/><color rgb="FF111827"/></font>'
        '<font><b/><sz val="11"/><name val="Calibri"/><color rgb="FFFFFFFF"/></font>'
        '</fonts>'
        '<fills count="3">'
        '<fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF047857"/></patternFill></fill>'
        '</fills>'
        '<borders count="2">'
        '<border><left/><right/><top/><bottom/><diagonal/></border>'
        '<border>'
        '<left style="thin"><color rgb="FFD1D5DB"/></left>'
        '<right style="thin"><color rgb="FFD1D5DB"/></right>'
        '<top style="thin"><color rgb="FFD1D5DB"/></top>'
        '<bottom style="thin"><color rgb="FFD1D5DB"/></bottom>'
        '<diagonal/></border>'
        '</borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1"/>'
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>'
        '</cellXfs>'
        '</styleSheet>',
      ),
    );

    final sb = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
    if (headerStyle) {
      sb.write('<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>');
    }
    if (colWidths != null && colWidths.isNotEmpty) {
      sb.write('<cols>');
      for (int i = 0; i < colWidths.length; i++) {
        sb.write('<col min="${i + 1}" max="${i + 1}" width="${colWidths[i]}" customWidth="1"/>');
      }
      sb.write('</cols>');
    }
    sb.write('<sheetData>');
    for (int r = 0; r < rows.length; r++) {
      final row = rows[r];
      sb.write('<row r="${r + 1}"${r == 0 && headerStyle ? ' ht="24" customHeight="1"' : ''}>');
      for (int c = 0; c < row.length; c++) {
        final val = row[c];
        final ref = '${_colLetters(c)}${r + 1}';
        final sAttr = (r == 0 && headerStyle) ? ' s="1"' : ' s="0"';
        if (val.isEmpty) {
          if (headerStyle && r == 0) sb.write('<c r="$ref"$sAttr/>');
          continue;
        }
        if (val.startsWith('=')) {
          sb.write('<c r="$ref"$sAttr><f>${_esc(val.substring(1))}</f></c>');
        } else {
          final numParsed = num.tryParse(val);
          final isCleanNum = numParsed != null &&
              (val == '0' || !RegExp(r'^0\d+').hasMatch(val));
          if (isCleanNum) {
            sb.write('<c r="$ref"$sAttr><v>${_esc(val)}</v></c>');
          } else {
            sb.write('<c r="$ref"$sAttr t="inlineStr"><is><t xml:space="preserve">${_esc(val)}</t></is></c>');
          }
        }
      }
      sb.write('</row>');
    }
    sb.write('</sheetData></worksheet>');
    vault.writeBytes('xl/worksheets/sheet1.xml', _utf8(sb.toString()));
    return vault.encodeToBytes();
  }

  /// Generates a clean, valid `.docx` document archive.
  static Uint8List buildDocx({
    required List<(String text, String style)> paragraphs,
  }) {
    final vault = OoxmlVault.empty();
    vault.writeBytes(
      '[Content_Types].xml',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
        '<Override PartName="/word/numbering.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"/>'
        '<Override PartName="/word/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>'
        '</Types>',
      ),
    );
    vault.writeBytes(
      '_rels/.rels',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>',
      ),
    );
    vault.writeBytes(
      'word/_rels/document.xml.rels',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering" Target="numbering.xml"/>'
        '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>'
        '</Relationships>',
      ),
    );
    vault.writeBytes('word/theme/theme1.xml', _utf8(_defaultThemeXml));
    vault.writeBytes(
      'word/styles.xml',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:rPr><w:sz w:val="22"/><w:color w:val="111827"/></w:rPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:pPr><w:spacing w:after="160"/></w:pPr><w:rPr><w:b/><w:sz w:val="44"/><w:color w:val="1D4ED8"/></w:rPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:pPr><w:spacing w:before="200" w:after="80"/></w:pPr><w:rPr><w:b/><w:sz w:val="32"/><w:color w:val="1E3A8A"/></w:rPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:pPr><w:spacing w:before="140" w:after="60"/></w:pPr><w:rPr><w:b/><w:sz w:val="26"/><w:color w:val="1F2937"/></w:rPr></w:style>'
        '</w:styles>',
      ),
    );
    vault.writeBytes(
      'word/numbering.xml',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="bullet"/><w:lvlText w:val="•"/></w:lvl></w:abstractNum>'
        '<w:abstractNum w:abstractNumId="2"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/></w:lvl></w:abstractNum>'
        '<w:num w:numId="1"><w:abstractNumId w:val="1"/></w:num>'
        '<w:num w:numId="2"><w:abstractNumId w:val="2"/></w:num>'
        '</w:numbering>',
      ),
    );

    final sb = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
        'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>',
      );
    for (final p in paragraphs) {
      var text = p.$1;
      final style = p.$2;
      sb.write('<w:p><w:pPr>');
      if (style == 'Bullet') {
        sb.write('<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>');
        if (text.startsWith('• ')) text = text.substring(2);
      } else if (style == 'Numbered') {
        sb.write('<w:numPr><w:ilvl w:val="0"/><w:numId w:val="2"/></w:numPr>');
        text = text.replaceFirst(RegExp(r'^\d+\.\s*'), '');
      } else if (style != 'Normal') {
        sb.write('<w:pStyle w:val="$style"/>');
      }
      sb.write('</w:pPr><w:r><w:t xml:space="preserve">${_esc(text)}</w:t></w:r></w:p>');
    }
    // Standard A4 section properties (11906 x 16838 twips, 1 inch margins)
    sb.write(
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr>'
      '</w:body></w:document>',
    );
    vault.writeBytes('word/document.xml', _utf8(sb.toString()));
    return vault.encodeToBytes();
  }

  /// Generates a clean, valid 16:9 `.pptx` presentation archive.
  static Uint8List buildPptx({
    required List<({String title, String body, String bgHex, String accentHex, String fgHex})> slides,
  }) {
    final vault = OoxmlVault.empty();
    final safeSlides = slides.isEmpty
        ? const [(title: 'Slide 1', body: '', bgHex: 'FFFFFF', accentHex: 'C2410C', fgHex: '111827')]
        : slides;

    final ct = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
      ..write('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
      ..write('<Default Extension="xml" ContentType="application/xml"/>')
      ..write('<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>')
      ..write('<Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>')
      ..write('<Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>')
      ..write('<Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>');
    for (int i = 0; i < safeSlides.length; i++) {
      ct.write('<Override PartName="/ppt/slides/slide${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>');
    }
    ct.write('</Types>');
    vault.writeBytes('[Content_Types].xml', _utf8(ct.toString()));

    vault.writeBytes(
      '_rels/.rels',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>'
        '</Relationships>',
      ),
    );
    vault.writeBytes('ppt/theme/theme1.xml', _utf8(_defaultThemeXml));

    vault.writeBytes(
      'ppt/slideMasters/slideMaster1.xml',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
        '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree></p:cSld>'
        '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'
        '<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>'
        '</p:sldMaster>',
      ),
    );
    vault.writeBytes(
      'ppt/slideMasters/_rels/slideMaster1.xml.rels',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>'
        '</Relationships>',
      ),
    );
    vault.writeBytes(
      'ppt/slideLayouts/slideLayout1.xml',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="blank">'
        '<p:cSld name="Blank"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree></p:cSld>'
        '</p:sldLayout>',
      ),
    );
    vault.writeBytes(
      'ppt/slideLayouts/_rels/slideLayout1.xml.rels',
      _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>'
        '</Relationships>',
      ),
    );

    final presRels = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">')
      ..write('<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/>')
      ..write('<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>');

    final pres = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" ')
      ..write('xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" ')
      ..write('xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">')
      ..write('<p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>')
      ..write('<p:sldIdLst>');

    for (int i = 0; i < safeSlides.length; i++) {
      final rid = 'rId${i + 3}';
      final sId = 256 + i;
      presRels.write('<Relationship Id="$rid" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide${i + 1}.xml"/>');
      pres.write('<p:sldId id="$sId" r:id="$rid"/>');

      final s = safeSlides[i];
      final bodyParas = s.body
          .split('\n')
          .map(
            (ln) => '<a:p><a:r><a:rPr lang="en-US" sz="2200">'
                '<a:solidFill><a:srgbClr val="${s.fgHex}"/></a:solidFill>'
                '</a:rPr><a:t>${_esc(ln)}</a:t></a:r></a:p>',
          )
          .join();
      final slideXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
          'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
          '<p:cSld>'
          '<p:bg><p:bgPr><a:solidFill><a:srgbClr val="${s.bgHex}"/></a:solidFill></p:bgPr></p:bg>'
          '<p:spTree>'
          '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>'
          // Accent bar shape
          '<p:sp><p:nvSpPr><p:cNvPr id="2" name="AccentBar"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
          '<p:spPr><a:xfrm><a:off x="838200" y="762000"/><a:ext cx="1400000" cy="95250"/></a:xfrm>'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>'
          '<a:solidFill><a:srgbClr val="${s.accentHex}"/></a:solidFill></p:spPr></p:sp>'
          // Title text box
          '<p:sp><p:nvSpPr><p:cNvPr id="3" name="Title"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>'
          '<p:spPr><a:xfrm><a:off x="838200" y="1066800"/><a:ext cx="10515600" cy="1219200"/></a:xfrm>'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>'
          '<p:txBody><a:bodyPr wrap="square"/><a:lstStyle/>'
          '<a:p><a:r><a:rPr lang="en-US" sz="4000" b="1">'
          '<a:solidFill><a:srgbClr val="${s.fgHex}"/></a:solidFill>'
          '</a:rPr><a:t>${_esc(s.title)}</a:t></a:r></a:p></p:txBody></p:sp>'
          // Body text box
          '<p:sp><p:nvSpPr><p:cNvPr id="4" name="Body"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>'
          '<p:spPr><a:xfrm><a:off x="838200" y="2514600"/><a:ext cx="10515600" cy="3505200"/></a:xfrm>'
          '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>'
          '<p:txBody><a:bodyPr wrap="square"/><a:lstStyle/>$bodyParas</p:txBody></p:sp>'
          '</p:spTree></p:cSld></p:sld>';
      vault.writeBytes('ppt/slides/slide${i + 1}.xml', _utf8(slideXml));
      vault.writeBytes(
        'ppt/slides/_rels/slide${i + 1}.xml.rels',
        _utf8(
          '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
          '</Relationships>',
        ),
      );
    }

    presRels.write('</Relationships>');
    pres.write('</p:sldIdLst><p:sldSz cx="12192000" cy="6858000" type="screen16x9"/></p:presentation>');
    vault.writeBytes('ppt/_rels/presentation.xml.rels', _utf8(presRels.toString()));
    vault.writeBytes('ppt/presentation.xml', _utf8(pres.toString()));
    return vault.encodeToBytes();
  }

  static Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

  static const String _defaultThemeXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Ibadia">'
      '<a:themeElements><a:clrScheme name="Ibadia">'
      '<a:dk1><a:srgbClr val="111827"/></a:dk1>'
      '<a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>'
      '<a:dk2><a:srgbClr val="064E3B"/></a:dk2>'
      '<a:lt2><a:srgbClr val="F3F4F6"/></a:lt2>'
      '<a:accent1><a:srgbClr val="047857"/></a:accent1>'
      '<a:accent2><a:srgbClr val="1D4ED8"/></a:accent2>'
      '<a:accent3><a:srgbClr val="C2410C"/></a:accent3>'
      '<a:accent4><a:srgbClr val="D97706"/></a:accent4>'
      '<a:accent5><a:srgbClr val="0284C7"/></a:accent5>'
      '<a:accent6><a:srgbClr val="7C3AED"/></a:accent6>'
      '<a:hlink><a:srgbClr val="1D4ED8"/></a:hlink>'
      '<a:folHlink><a:srgbClr val="6D28D9"/></a:folHlink>'
      '</a:clrScheme></a:themeElements></a:theme>';
}
