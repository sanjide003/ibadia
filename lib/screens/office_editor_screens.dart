import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../services/office_zip_codec.dart';
import '../services/spreadsheet_formula_engine.dart';
import '../services/studio_pdf_export.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/web_pwa_widgets.dart';

class _LegacyOfficeFallbackView extends StatelessWidget {
  final MediaLibraryItem item;
  final AppStrings strings;

  const _LegacyOfficeFallbackView({
    required this.item,
    required this.strings,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = MediaFormatMeta.accent(item.kind);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Icon(MediaFormatMeta.icon(item.kind), size: 40, color: accent),
            ),
            const SizedBox(height: 16),
            Text(
              item.name,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              strings.anyFileLegacyBinaryNote,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final ok = await MediaLibraryBridge.instance.openExternalApp(
                  filePath: item.path,
                  contentUri: item.contentUri,
                  mimeType: item.mimeType,
                );
                if (!ok && context.mounted) {
                  showTopForegroundNotice(
                    context,
                    message: strings.mediaOpenError,
                    textDirection: strings.textDirection,
                  );
                }
              },
              icon: const Icon(Icons.open_in_new_rounded, size: 19),
              label: Text(strings.anyFileOpenExternal),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showFindReplaceDialog(
  BuildContext context, {
  required AppStrings strings,
  required void Function(String find, String replace) onReplaceAll,
}) async {
  final findCtrl = TextEditingController();
  final repCtrl = TextEditingController();
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(strings.proFindReplace),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: findCtrl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: strings.proFindHint,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: repCtrl,
            decoration: InputDecoration(
              labelText: strings.proReplaceHint,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(strings.anyFileCancel),
        ),
        FilledButton(
          onPressed: () {
            final f = findCtrl.text;
            if (f.isNotEmpty) onReplaceAll(f, repCtrl.text);
            Navigator.pop(ctx);
          },
          child: Text(strings.proReplaceAll),
        ),
      ],
    ),
  );
  findCtrl.dispose();
  repCtrl.dispose();
}

// ---------------------------------------------------------------------------
// 1. MS EXCEL-STYLE PRO SPREADSHEET STUDIO (XLSX / CSV)
// ---------------------------------------------------------------------------

class ExcelEditorScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;

  const ExcelEditorScreen({
    super.key,
    required this.item,
    required this.initialMeta,
  });

  @override
  ConsumerState<ExcelEditorScreen> createState() => _ExcelEditorScreenState();
}

class _ExcelEditorScreenState extends ConsumerState<ExcelEditorScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _formulaCtrl = TextEditingController();
  final List<List<OfficeSheet>> _undoStack = [];
  final List<List<OfficeSheet>> _redoStack = [];

  OfficeSpreadsheet? _workbook;
  List<OfficeSheet> _sheets = [];
  int _sheetIdx = 0;
  int _selRow = 0;
  int _selCol = 0;
  double _colWidth = 116.0;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  bool _isStarred = false;
  bool _isLegacy = false;
  String _search = '';

  final Map<String, Color> _cellBg = {};
  final Set<String> _boldCells = {};

  @override
  void initState() {
    super.initState();
    _isStarred = widget.initialMeta.isStarred;
    _isLegacy =
        MediaFormatMeta.isLegacyBinaryOffice(widget.item.effectiveExtension);
    if (_isLegacy) {
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _formulaCtrl.dispose();
    super.dispose();
  }

  String _cellKey(int r, int c) => '$_sheetIdx:$r:$c';

  List<OfficeSheet> _cloneSheets(List<OfficeSheet> src) => src
      .map(
        (s) => OfficeSheet(
          name: s.name,
          xmlPath: s.xmlPath,
          rows: s.rows.map((r) => List<String>.from(r)).toList(),
        ),
      )
      .toList();

  void _pushUndo() {
    _undoStack.add(_cloneSheets(_sheets));
    if (_undoStack.length > 30) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_cloneSheets(_sheets));
    setState(() {
      _sheets = _undoStack.removeLast();
      _sheetIdx = _sheetIdx.clamp(0, _sheets.length - 1);
      _dirty = true;
    });
    _syncFormulaBar();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_cloneSheets(_sheets));
    setState(() {
      _sheets = _redoStack.removeLast();
      _sheetIdx = _sheetIdx.clamp(0, _sheets.length - 1);
      _dirty = true;
    });
    _syncFormulaBar();
  }

  Future<void> _load() async {
    final bytes = await readMediaItemBytes(widget.item);
    if (!mounted) return;
    if (bytes == null || bytes.isEmpty) {
      setState(() {
        _loading = false;
        _sheets = [
          const OfficeSheet(
            name: 'Sheet1',
            xmlPath: '',
            rows: [
              ['Item', 'Qty', 'Price', 'Total'],
              ['Book', '2', '150', '=B2*C2'],
              ['Sum', '', '', '=SUM(D2:D2)'],
            ],
          ),
        ];
      });
      _syncFormulaBar();
      return;
    }

    final ext = widget.item.effectiveExtension;
    final parsed = ext == 'csv'
        ? OfficeZipCodec.parseCsv(bytes)
        : OfficeZipCodec.parseXlsx(bytes);
    setState(() {
      _workbook = parsed;
      _sheets = parsed.sheets.isNotEmpty
          ? _cloneSheets(parsed.sheets)
          : [
              const OfficeSheet(name: 'Sheet1', xmlPath: '', rows: [
                ['']
              ]),
            ];
      _loading = false;
    });
    _syncFormulaBar();
  }

  OfficeSheet get _activeSheet => _sheets[_sheetIdx];

  int get _colCount {
    int maxC = 5;
    for (final r in _activeSheet.rows) {
      if (r.length > maxC) maxC = r.length;
    }
    return maxC;
  }

  void _syncFormulaBar() {
    if (_sheets.isEmpty) return;
    final rows = _activeSheet.rows;
    if (_selRow >= 0 &&
        _selRow < rows.length &&
        _selCol >= 0 &&
        _selCol < rows[_selRow].length) {
      _formulaCtrl.text = rows[_selRow][_selCol];
    } else {
      _formulaCtrl.text = '';
    }
  }

  void _setCell(int r, int c, String value) {
    _pushUndo();
    final rows = _activeSheet.rows;
    while (rows.length <= r) {
      rows.add(List<String>.filled(_colCount, ''));
    }
    while (rows[r].length <= c) {
      rows[r].add('');
    }
    setState(() {
      rows[r][c] = value;
      _dirty = true;
    });
  }

  void _sortBySelectedColumn({required bool ascending}) {
    final rows = _activeSheet.rows;
    if (rows.length <= 2) return;
    _pushUndo();
    final header = rows.first;
    final body = rows.sublist(1);
    body.sort((a, b) {
      final av = _selCol < a.length ? a[_selCol] : '';
      final bv = _selCol < b.length ? b[_selCol] : '';
      final an = double.tryParse(av);
      final bn = double.tryParse(bv);
      final cmp = (an != null && bn != null)
          ? an.compareTo(bn)
          : av.toLowerCase().compareTo(bv.toLowerCase());
      return ascending ? cmp : -cmp;
    });
    setState(() {
      _sheets[_sheetIdx] = OfficeSheet(
        name: _activeSheet.name,
        xmlPath: _activeSheet.xmlPath,
        rows: [header, ...body],
      );
      _dirty = true;
    });
  }

  Future<void> _save(AppStrings t) async {
    if (_saving || _isLegacy) return;
    final mode = await showSaveOriginalOrDuplicateDialog(context, strings: t);
    if (mode == SaveTargetMode.cancel || !mounted) return;
    setState(() => _saving = true);
    try {
      final ext = widget.item.effectiveExtension;
      final isXlsx = ext == 'xlsx';
      final wb = OfficeSpreadsheet(
        sheets: _sheets,
        isXlsx: isXlsx,
        originalBytes: _workbook?.originalBytes,
      );
      final Uint8List outBytes = isXlsx
          ? OfficeZipCodec.encodeXlsx(wb)
          : OfficeZipCodec.encodeCsv(_activeSheet.rows);
      final res = await saveEditedMediaBytes(
        context,
        strings: t,
        item: widget.item,
        bytes: outBytes,
        mode: mode,
        suggestedFileName: widget.item.name,
      );
      if (res.saved && mounted) {
        setState(() => _dirty = false);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final accent = MediaFormatMeta.accent(MediaKind.excel);
    final cols = _sheets.isEmpty ? 5 : _colCount;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await confirmDiscardUnsavedChanges(context, strings: t);
        if (ok && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: headerBg,
          foregroundColor: Colors.white,
          title: Text(
            widget.item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          actions: [
            if (!_isLegacy) ...[
              IconButton(
                tooltip: t.proUndo,
                onPressed: _undoStack.isEmpty ? null : _undo,
                icon: const Icon(Icons.undo_rounded, size: 20),
              ),
              IconButton(
                tooltip: t.proRedo,
                onPressed: _redoStack.isEmpty ? null : _redo,
                icon: const Icon(Icons.redo_rounded, size: 20),
              ),
              IconButton(
                tooltip: t.anyFileSaveChanges,
                onPressed: _saving ? null : () => unawaited(_save(t)),
                icon: const Icon(Icons.save_rounded),
              ),
            ],
            PopupMenuButton<String>(
              onSelected: (act) async {
                if (act == 'star') {
                  final m = await confirmUnstarAndToggle(
                    context,
                    strings: t,
                    itemKey: widget.item.stableKey,
                    currentlyStarred: _isStarred,
                  );
                  if (m != null && mounted) {
                    setState(() => _isStarred = m.isStarred);
                  }
                } else if (act == 'find') {
                  await _showFindReplaceDialog(
                    context,
                    strings: t,
                    onReplaceAll: (find, rep) {
                      _pushUndo();
                      setState(() {
                        for (final r in _activeSheet.rows) {
                          for (int c = 0; c < r.length; c++) {
                            r[c] = r[c].replaceAll(find, rep);
                          }
                        }
                        _dirty = true;
                      });
                      _syncFormulaBar();
                    },
                  );
                } else if (act == 'pdf') {
                  final evaluated = _activeSheet.rows
                      .asMap()
                      .entries
                      .map(
                        (re) => List<String>.generate(
                          cols,
                          (c) => SpreadsheetFormulaEngine.evaluateCell(
                            _activeSheet.rows,
                            re.key,
                            c,
                          ),
                        ),
                      )
                      .toList();
                  final ok = await StudioPdfExport.exportSpreadsheet(
                    title: widget.item.name,
                    sheetName: _activeSheet.name,
                    rows: evaluated,
                  );
                  if (context.mounted) {
                    showTopForegroundNotice(
                      context,
                      message: ok
                          ? t.anyFileExportedToDownloads
                          : t.anyFileSaveFailed,
                      textDirection: t.textDirection,
                    );
                  }
                } else if (act == 'sort_asc') {
                  _sortBySelectedColumn(ascending: true);
                } else if (act == 'sort_desc') {
                  _sortBySelectedColumn(ascending: false);
                } else if (act == 'width') {
                  setState(() {
                    _colWidth = _colWidth >= 180 ? 90 : _colWidth + 32;
                  });
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'star',
                  child: Text(_isStarred ? t.mediaTabStarred : 'Star'),
                ),
                if (!_isLegacy) ...[
                  PopupMenuItem(value: 'find', child: Text(t.proFindReplace)),
                  PopupMenuItem(value: 'sort_asc', child: Text(t.proSortAsc)),
                  PopupMenuItem(value: 'sort_desc', child: Text(t.proSortDesc)),
                  PopupMenuItem(value: 'width', child: Text(t.proColumnWidth)),
                  PopupMenuItem(value: 'pdf', child: Text(t.anyFileExportPdf)),
                ],
              ],
            ),
          ],
        ),
        body: _isLegacy
            ? _LegacyOfficeFallbackView(item: widget.item, strings: t)
            : _loading
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    children: [
                      // MS Excel Ribbon Toolbar
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        color: isDark
                            ? const Color(0xFF14201A)
                            : const Color(0xFFECFDF5),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ActionChip(
                                avatar: const Icon(Icons.add_rounded, size: 16),
                                label: Text(t.anyFileAddRow,
                                    style: const TextStyle(fontSize: 11.5)),
                                onPressed: () {
                                  _pushUndo();
                                  setState(() {
                                    _activeSheet.rows
                                        .add(List<String>.filled(cols, ''));
                                    _dirty = true;
                                  });
                                },
                              ),
                              const SizedBox(width: 6),
                              ActionChip(
                                avatar:
                                    const Icon(Icons.view_column_rounded, size: 16),
                                label: Text(t.proAddColumn,
                                    style: const TextStyle(fontSize: 11.5)),
                                onPressed: () {
                                  _pushUndo();
                                  setState(() {
                                    for (final r in _activeSheet.rows) {
                                      r.add('');
                                    }
                                    _dirty = true;
                                  });
                                },
                              ),
                              const SizedBox(width: 6),
                              FilterChip(
                                selected: _boldCells
                                    .contains(_cellKey(_selRow, _selCol)),
                                label: const Text('B',
                                    style: TextStyle(fontWeight: FontWeight.w900)),
                                onSelected: (v) {
                                  setState(() {
                                    final k = _cellKey(_selRow, _selCol);
                                    if (v) {
                                      _boldCells.add(k);
                                    } else {
                                      _boldCells.remove(k);
                                    }
                                  });
                                },
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Highlight cell',
                                icon: const Icon(Icons.format_color_fill_rounded,
                                    size: 18),
                                onPressed: () {
                                  setState(() {
                                    final k = _cellKey(_selRow, _selCol);
                                    if (_cellBg.containsKey(k)) {
                                      _cellBg.remove(k);
                                    } else {
                                      _cellBg[k] = const Color(0xFFFEF08A);
                                    }
                                  });
                                },
                              ),
                              IconButton(
                                tooltip: t.anyFileDeleteRow,
                                icon: const Icon(Icons.delete_outline_rounded,
                                    size: 18, color: Color(0xFFDC2626)),
                                onPressed: _activeSheet.rows.length <= 1
                                    ? null
                                    : () {
                                        _pushUndo();
                                        setState(() {
                                          _activeSheet.rows.removeAt(_selRow
                                              .clamp(
                                                  0,
                                                  _activeSheet.rows.length -
                                                      1));
                                          _selRow = _selRow.clamp(
                                              0, _activeSheet.rows.length - 1);
                                          _dirty = true;
                                        });
                                        _syncFormulaBar();
                                      },
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 150,
                                height: 34,
                                child: TextField(
                                  controller: _searchCtrl,
                                  onChanged: (v) =>
                                      setState(() => _search = v.toLowerCase()),
                                  decoration: InputDecoration(
                                    hintText: t.anyFileSearchCells,
                                    isDense: true,
                                    prefixIcon: const Icon(Icons.search, size: 16),
                                    contentPadding: EdgeInsets.zero,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Formula Bar (fx)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF101714) : Colors.white,
                          border: Border(
                            bottom: BorderSide(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outlineVariant
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${SpreadsheetFormulaEngine.colLabel(_selCol)}${_selRow + 1}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  color: accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'fx',
                              style: TextStyle(
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w900,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _formulaCtrl,
                                onSubmitted: (v) =>
                                    _setCell(_selRow, _selCol, v),
                                decoration: InputDecoration(
                                  hintText: t.proFormulaHint,
                                  isDense: true,
                                  border: InputBorder.none,
                                ),
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.check_circle_rounded,
                                  color: accent, size: 22),
                              onPressed: () =>
                                  _setCell(_selRow, _selCol, _formulaCtrl.text),
                            ),
                          ],
                        ),
                      ),

                      // Sticky Grid (A,B,C... column headers + 1,2,3... row numbers)
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: 48.0 + cols * _colWidth,
                            child: Column(
                              children: [
                                // Column header row
                                Container(
                                  height: 30,
                                  color: isDark
                                      ? const Color(0xFF1F2A25)
                                      : const Color(0xFFE5EAE7),
                                  child: Row(
                                    children: [
                                      const SizedBox(width: 48),
                                      for (int c = 0; c < cols; c++)
                                        Container(
                                          width: _colWidth,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: c == _selCol
                                                ? accent.withValues(alpha: 0.2)
                                                : null,
                                            border: Border(
                                              right: BorderSide(
                                                color: Colors.grey
                                                    .withValues(alpha: 0.35),
                                              ),
                                            ),
                                          ),
                                          child: Text(
                                            SpreadsheetFormulaEngine.colLabel(c),
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: c == _selCol ? accent : null,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                // Data rows
                                Expanded(
                                  child: ListView.builder(
                                    itemCount: _activeSheet.rows.length,
                                    itemBuilder: (_, r) {
                                      return Row(
                                        children: [
                                          Container(
                                            width: 48,
                                            height: 36,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: r == _selRow
                                                  ? accent.withValues(
                                                      alpha: 0.18)
                                                  : (isDark
                                                      ? const Color(0xFF1A221F)
                                                      : const Color(
                                                          0xFFF1F5F3)),
                                              border: Border(
                                                right: BorderSide(
                                                  color: Colors.grey
                                                      .withValues(alpha: 0.35),
                                                ),
                                                bottom: BorderSide(
                                                  color: Colors.grey
                                                      .withValues(alpha: 0.25),
                                                ),
                                              ),
                                            ),
                                            child: Text(
                                              '${r + 1}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: r == _selRow
                                                    ? accent
                                                    : null,
                                              ),
                                            ),
                                          ),
                                          for (int c = 0; c < cols; c++)
                                            Builder(builder: (_) {
                                              final raw =
                                                  c < _activeSheet.rows[r].length
                                                      ? _activeSheet.rows[r][c]
                                                      : '';
                                              final display =
                                                  SpreadsheetFormulaEngine
                                                      .evaluateCell(
                                                _activeSheet.rows,
                                                r,
                                                c,
                                              );
                                              final selected =
                                                  r == _selRow && c == _selCol;
                                              final matched =
                                                  _search.isNotEmpty &&
                                                      display
                                                          .toLowerCase()
                                                          .contains(_search);
                                              final k = _cellKey(r, c);
                                              final bg = selected
                                                  ? accent.withValues(alpha: 0.1)
                                                  : matched
                                                      ? const Color(0xFFFDE68A)
                                                      : _cellBg[k];
                                              return InkWell(
                                                onTap: () {
                                                  setState(() {
                                                    _selRow = r;
                                                    _selCol = c;
                                                  });
                                                  _syncFormulaBar();
                                                },
                                                child: Container(
                                                  width: _colWidth,
                                                  height: 36,
                                                  padding: const EdgeInsets
                                                      .symmetric(horizontal: 7),
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  decoration: BoxDecoration(
                                                    color: bg,
                                                    border: Border.all(
                                                      color: selected
                                                          ? accent
                                                          : Colors.grey
                                                              .withValues(
                                                                  alpha: 0.22),
                                                      width: selected ? 2 : 0.6,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    display,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight: (r == 0 ||
                                                              _boldCells
                                                                  .contains(k))
                                                          ? FontWeight.w800
                                                          : FontWeight.w500,
                                                      color: raw.startsWith('=')
                                                          ? accent
                                                          : null,
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Multi-sheet tab bar
                      Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        color: isDark
                            ? const Color(0xFF141D19)
                            : const Color(0xFFF1F5F3),
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (int i = 0; i < _sheets.length; i++)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 3),
                                child: ChoiceChip(
                                  selected: _sheetIdx == i,
                                  label: Text(_sheets[i].name),
                                  onSelected: (_) {
                                    setState(() {
                                      _sheetIdx = i;
                                      _selRow = 0;
                                      _selCol = 0;
                                    });
                                    _syncFormulaBar();
                                  },
                                ),
                              ),
                            IconButton(
                              tooltip: t.proAddSheet,
                              icon: const Icon(Icons.add_box_outlined, size: 20),
                              onPressed: () {
                                _pushUndo();
                                setState(() {
                                  _sheets.add(
                                    OfficeSheet(
                                      name: 'Sheet${_sheets.length + 1}',
                                      xmlPath: '',
                                      rows: [
                                        ['A', 'B', 'C'],
                                        ['', '', ''],
                                      ],
                                    ),
                                  );
                                  _sheetIdx = _sheets.length - 1;
                                  _selRow = 0;
                                  _selCol = 0;
                                  _dirty = true;
                                });
                                _syncFormulaBar();
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. MS WORD-STYLE PRO DOCUMENT STUDIO (DOCX / TXT / MD / JSON / RTF)
// ---------------------------------------------------------------------------

class WordTextEditorScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;

  const WordTextEditorScreen({
    super.key,
    required this.item,
    required this.initialMeta,
  });

  @override
  ConsumerState<WordTextEditorScreen> createState() =>
      _WordTextEditorScreenState();
}

class _WordTextEditorScreenState extends ConsumerState<WordTextEditorScreen> {
  final TextEditingController _ctrl = TextEditingController();
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  String _lastSnapshot = '';

  Uint8List? _originalBytes;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  bool _isStarred = false;
  bool _isLegacy = false;
  bool _readMode = false;
  bool _isBold = false;
  bool _isItalic = false;
  bool _isUnderline = false;
  bool _isStrike = false;
  bool _isRtl = false;
  double _fontSize = 15;
  TextAlign _align = TextAlign.start;
  Color _textColor = const Color(0xFF111827);

  @override
  void initState() {
    super.initState();
    _isStarred = widget.initialMeta.isStarred;
    _isLegacy =
        MediaFormatMeta.isLegacyBinaryOffice(widget.item.effectiveExtension);
    if (_isLegacy) {
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _recordUndo(String prev) {
    if (_undoStack.isNotEmpty && _undoStack.last == prev) return;
    _undoStack.add(prev);
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_ctrl.text);
    final next = _undoStack.removeLast();
    _lastSnapshot = next;
    setState(() {
      _ctrl.text = next;
      _dirty = true;
    });
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_ctrl.text);
    final next = _redoStack.removeLast();
    _lastSnapshot = next;
    setState(() {
      _ctrl.text = next;
      _dirty = true;
    });
  }

  void _insertAtCursor(String snippet) {
    _recordUndo(_ctrl.text);
    final sel = _ctrl.selection;
    final text = _ctrl.text;
    final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
    final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;
    final next = text.replaceRange(start, end, snippet);
    _lastSnapshot = next;
    setState(() {
      _ctrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: start + snippet.length),
      );
      _dirty = true;
    });
  }

  Future<void> _load() async {
    final bytes = await readMediaItemBytes(widget.item);
    if (!mounted) return;
    String text = '';
    if (bytes != null && bytes.isNotEmpty) {
      _originalBytes = bytes;
      final ext = widget.item.effectiveExtension;
      if (ext == 'docx') {
        text = OfficeZipCodec.readDocxText(bytes);
      } else {
        text = utf8.decode(bytes, allowMalformed: true);
      }
    }
    _ctrl.text = text;
    _lastSnapshot = text;
    setState(() => _loading = false);
  }

  Future<void> _save(AppStrings t) async {
    if (_saving || _isLegacy) return;
    final mode = await showSaveOriginalOrDuplicateDialog(context, strings: t);
    if (mode == SaveTargetMode.cancel || !mounted) return;
    setState(() => _saving = true);
    try {
      final ext = widget.item.effectiveExtension;
      final isDocx = ext == 'docx' && _originalBytes != null;
      final Uint8List outBytes = isDocx
          ? OfficeZipCodec.writeDocxText(_originalBytes!, _ctrl.text)
          : Uint8List.fromList(utf8.encode(_ctrl.text));
      final res = await saveEditedMediaBytes(
        context,
        strings: t,
        item: widget.item,
        bytes: outBytes,
        mode: mode,
        suggestedFileName: widget.item.name,
      );
      if (res.saved && mounted) {
        setState(() => _dirty = false);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final words = _ctrl.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final chars = _ctrl.text.length;
    final readMin = (words / 200).ceil().clamp(1, 999);

    final decoration = TextDecoration.combine([
      if (_isUnderline) TextDecoration.underline,
      if (_isStrike) TextDecoration.lineThrough,
    ]);

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await confirmDiscardUnsavedChanges(context, strings: t);
        if (ok && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: headerBg,
          foregroundColor: Colors.white,
          title: Text(
            widget.item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          actions: [
            if (!_isLegacy) ...[
              IconButton(
                tooltip: _readMode ? t.proEditMode : t.proReadMode,
                icon: Icon(_readMode ? Icons.edit_rounded : Icons.chrome_reader_mode_rounded, size: 20),
                onPressed: () => setState(() => _readMode = !_readMode),
              ),
              IconButton(
                tooltip: t.proUndo,
                onPressed: _undoStack.isEmpty ? null : _undo,
                icon: const Icon(Icons.undo_rounded, size: 20),
              ),
              IconButton(
                tooltip: t.proRedo,
                onPressed: _redoStack.isEmpty ? null : _redo,
                icon: const Icon(Icons.redo_rounded, size: 20),
              ),
              IconButton(
                tooltip: t.anyFileSaveChanges,
                onPressed: _saving ? null : () => unawaited(_save(t)),
                icon: const Icon(Icons.save_rounded),
              ),
            ],
            PopupMenuButton<String>(
              onSelected: (act) async {
                if (act == 'star') {
                  final m = await confirmUnstarAndToggle(
                    context,
                    strings: t,
                    itemKey: widget.item.stableKey,
                    currentlyStarred: _isStarred,
                  );
                  if (m != null && mounted) {
                    setState(() => _isStarred = m.isStarred);
                  }
                } else if (act == 'find') {
                  await _showFindReplaceDialog(
                    context,
                    strings: t,
                    onReplaceAll: (find, rep) {
                      _recordUndo(_ctrl.text);
                      final next = _ctrl.text.replaceAll(find, rep);
                      _lastSnapshot = next;
                      setState(() {
                        _ctrl.text = next;
                        _dirty = true;
                      });
                    },
                  );
                } else if (act == 'pdf') {
                  final ok = await StudioPdfExport.exportTextDocument(
                    title: widget.item.name,
                    body: _ctrl.text,
                  );
                  if (context.mounted) {
                    showTopForegroundNotice(
                      context,
                      message: ok
                          ? t.anyFileExportedToDownloads
                          : t.anyFileSaveFailed,
                      textDirection: t.textDirection,
                    );
                  }
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'star',
                  child: Text(_isStarred ? t.mediaTabStarred : 'Star'),
                ),
                if (!_isLegacy) ...[
                  PopupMenuItem(value: 'find', child: Text(t.proFindReplace)),
                  PopupMenuItem(value: 'pdf', child: Text(t.anyFileExportPdf)),
                ],
              ],
            ),
          ],
        ),
        body: _isLegacy
            ? _LegacyOfficeFallbackView(item: widget.item, strings: t)
            : _loading
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    children: [
                      // MS Word Formatting Ribbon
                      if (!_readMode)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          color: isDark
                              ? const Color(0xFF121A2A)
                              : const Color(0xFFEFF6FF),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _RibbonToggle(
                                  label: 'B',
                                  active: _isBold,
                                  bold: true,
                                  onTap: () =>
                                      setState(() => _isBold = !_isBold),
                                ),
                                _RibbonToggle(
                                  label: 'I',
                                  active: _isItalic,
                                  italic: true,
                                  onTap: () =>
                                      setState(() => _isItalic = !_isItalic),
                                ),
                                _RibbonToggle(
                                  label: 'U',
                                  active: _isUnderline,
                                  onTap: () => setState(
                                      () => _isUnderline = !_isUnderline),
                                ),
                                _RibbonToggle(
                                  label: 'S',
                                  active: _isStrike,
                                  onTap: () =>
                                      setState(() => _isStrike = !_isStrike),
                                ),
                                const SizedBox(width: 6),
                                _RibbonBtn(
                                  icon: Icons.title_rounded,
                                  tooltip: 'H1',
                                  onTap: () => _insertAtCursor('# '),
                                ),
                                _RibbonBtn(
                                  icon: Icons.text_fields_rounded,
                                  tooltip: 'H2',
                                  onTap: () => _insertAtCursor('## '),
                                ),
                                _RibbonBtn(
                                  icon: Icons.format_align_left_rounded,
                                  tooltip: t.proAlignLeft,
                                  onTap: () => setState(
                                      () => _align = TextAlign.left),
                                ),
                                _RibbonBtn(
                                  icon: Icons.format_align_center_rounded,
                                  tooltip: t.proAlignCenter,
                                  onTap: () => setState(
                                      () => _align = TextAlign.center),
                                ),
                                _RibbonBtn(
                                  icon: Icons.format_align_right_rounded,
                                  tooltip: t.proAlignRight,
                                  onTap: () => setState(
                                      () => _align = TextAlign.right),
                                ),
                                _RibbonBtn(
                                  icon: Icons.format_list_bulleted_rounded,
                                  tooltip: t.proBullets,
                                  onTap: () => _insertAtCursor('\n• '),
                                ),
                                _RibbonBtn(
                                  icon: Icons.format_list_numbered_rounded,
                                  tooltip: t.proNumbered,
                                  onTap: () => _insertAtCursor('\n1. '),
                                ),
                                _RibbonBtn(
                                  icon: Icons.horizontal_rule_rounded,
                                  tooltip: t.proInsertDivider,
                                  onTap: () => _insertAtCursor('\n---\n'),
                                ),
                                _RibbonBtn(
                                  icon: Icons.calendar_today_rounded,
                                  tooltip: t.proInsertDate,
                                  onTap: () {
                                    final now = DateTime.now();
                                    _insertAtCursor(
                                        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}');
                                  },
                                ),
                                _RibbonBtn(
                                  icon: Icons.format_textdirection_r_to_l_rounded,
                                  tooltip: 'RTL',
                                  onTap: () =>
                                      setState(() => _isRtl = !_isRtl),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.remove_rounded, size: 17),
                                  onPressed: () => setState(() => _fontSize =
                                      (_fontSize - 1).clamp(11.0, 30.0)),
                                ),
                                Text('${_fontSize.round()}',
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800)),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.add_rounded, size: 17),
                                  onPressed: () => setState(() => _fontSize =
                                      (_fontSize + 1).clamp(11.0, 30.0)),
                                ),
                                for (final c in const [
                                  Color(0xFF111827),
                                  Color(0xFF1D4ED8),
                                  Color(0xFF047857),
                                  Color(0xFFDC2626),
                                ])
                                  GestureDetector(
                                    onTap: () =>
                                        setState(() => _textColor = c),
                                    child: Container(
                                      width: 20,
                                      height: 20,
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 3),
                                      decoration: BoxDecoration(
                                        color: c,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: _textColor == c
                                              ? Colors.amber
                                              : Colors.white,
                                          width: _textColor == c ? 2.5 : 1,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),

                      // Document Page Sheet
                      Expanded(
                        child: Container(
                          color: isDark
                              ? const Color(0xFF0E1311)
                              : const Color(0xFFE5E7EB),
                          padding: const EdgeInsets.all(12),
                          child: Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF171E1B)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.08),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                            child: Directionality(
                              textDirection: _isRtl
                                  ? TextDirection.rtl
                                  : t.textDirection,
                              child: _readMode
                                  ? SingleChildScrollView(
                                      child: SelectableText(
                                        _ctrl.text.isEmpty
                                            ? t.anyFileNoTextExtracted
                                            : _ctrl.text,
                                        textAlign: _align,
                                        style: TextStyle(
                                          fontSize: _fontSize,
                                          height: 1.65,
                                          color: isDark
                                              ? Colors.white
                                              : _textColor,
                                          fontWeight: _isBold
                                              ? FontWeight.w700
                                              : FontWeight.w400,
                                          fontStyle: _isItalic
                                              ? FontStyle.italic
                                              : FontStyle.normal,
                                          decoration: decoration,
                                        ),
                                      ),
                                    )
                                  : TextField(
                                      controller: _ctrl,
                                      maxLines: null,
                                      expands: true,
                                      textAlign: _align,
                                      textAlignVertical: TextAlignVertical.top,
                                      onChanged: (v) {
                                        if ((v.length - _lastSnapshot.length)
                                                .abs() >
                                            6) {
                                          _recordUndo(_lastSnapshot);
                                          _lastSnapshot = v;
                                        }
                                        setState(() => _dirty = true);
                                      },
                                      style: TextStyle(
                                        fontSize: _fontSize,
                                        height: 1.6,
                                        color: isDark
                                            ? Colors.white
                                            : _textColor,
                                        fontWeight: _isBold
                                            ? FontWeight.w700
                                            : FontWeight.w400,
                                        fontStyle: _isItalic
                                            ? FontStyle.italic
                                            : FontStyle.normal,
                                        decoration: decoration,
                                      ),
                                      decoration: InputDecoration(
                                        border: InputBorder.none,
                                        hintText: t.anyFileNoTextExtracted,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),

                      // Word status bar
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 6),
                        color: isDark
                            ? const Color(0xFF141D19)
                            : const Color(0xFFF3F4F6),
                        child: Row(
                          children: [
                            Text(
                              '$words ${t.anyFileWordsCount}  •  $chars chars  •  ~${readMin}m read',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            if (_dirty)
                              const Text(
                                '●',
                                style: TextStyle(
                                  color: Color(0xFFD97706),
                                  fontSize: 14,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

class _RibbonToggle extends StatelessWidget {
  final String label;
  final bool active;
  final bool bold;
  final bool italic;
  final VoidCallback onTap;

  const _RibbonToggle({
    required this.label,
    required this.active,
    this.bold = false,
    this.italic = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? const Color(0xFF1D4ED8) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
            color: active ? Colors.white : null,
          ),
        ),
      ),
    );
  }
}

class _RibbonBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _RibbonBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: tooltip,
      icon: Icon(icon, size: 19),
      onPressed: onTap,
    );
  }
}

// ---------------------------------------------------------------------------
// 3. MS POWERPOINT-STYLE PRO PRESENTATION STUDIO (PPTX)
// ---------------------------------------------------------------------------

class _SlideTheme {
  final String name;
  final Color bg;
  final Color fg;
  final Color accent;
  const _SlideTheme(this.name, this.bg, this.fg, this.accent);
}

const List<_SlideTheme> _kSlideThemes = [
  _SlideTheme('Classic', Color(0xFFFFFFFF), Color(0xFF111827), Color(0xFFEA580C)),
  _SlideTheme('Emerald', Color(0xFF064E3B), Color(0xFFFFFFFF), Color(0xFF34D399)),
  _SlideTheme('Midnight', Color(0xFF0F172A), Color(0xFFFFFFFF), Color(0xFF38BDF8)),
  _SlideTheme('Sand', Color(0xFFFEF3C7), Color(0xFF451A03), Color(0xFFB45309)),
  _SlideTheme('Ocean', Color(0xFFE0F2FE), Color(0xFF0C4A6E), Color(0xFF0284C7)),
];

class PptViewerEditorScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;

  const PptViewerEditorScreen({
    super.key,
    required this.item,
    required this.initialMeta,
  });

  @override
  ConsumerState<PptViewerEditorScreen> createState() =>
      _PptViewerEditorScreenState();
}

class _PptViewerEditorScreenState extends ConsumerState<PptViewerEditorScreen> {
  final PageController _pageCtrl = PageController();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _bodyCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();

  List<OfficeSlide> _slides = [];
  final Map<int, String> _speakerNotes = {};
  Uint8List? _originalBytes;
  int _idx = 0;
  int _themeIdx = 0;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  bool _isStarred = false;
  bool _isLegacy = false;
  bool _presenting = false;
  bool _laserMode = false;
  Offset? _laserPos;
  int _presentSeconds = 0;
  Timer? _presentTimer;

  @override
  void initState() {
    super.initState();
    _isStarred = widget.initialMeta.isStarred;
    _isLegacy =
        MediaFormatMeta.isLegacyBinaryOffice(widget.item.effectiveExtension);
    if (_isLegacy) {
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _presentTimer?.cancel();
    _pageCtrl.dispose();
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final bytes = await readMediaItemBytes(widget.item);
    if (!mounted) return;
    if (bytes != null && bytes.isNotEmpty) {
      _originalBytes = bytes;
      _slides = OfficeZipCodec.readPptxSlides(bytes);
    }
    if (_slides.isEmpty) {
      _slides = [
        const OfficeSlide(
          number: 1,
          xmlPath: 'ppt/slides/slide1.xml',
          title: 'Slide 1',
          body: 'Tap to add your presentation points',
        ),
      ];
    }
    _syncEditors();
    setState(() => _loading = false);
  }

  void _syncEditors() {
    if (_slides.isEmpty) return;
    final s = _slides[_idx.clamp(0, _slides.length - 1)];
    _titleCtrl.text = s.title;
    _bodyCtrl.text = s.body;
    _notesCtrl.text = _speakerNotes[s.number] ?? '';
  }

  void _applyEditorToSlide() {
    if (_slides.isEmpty) return;
    setState(() {
      _slides[_idx] = _slides[_idx].copyWith(
        title: _titleCtrl.text,
        body: _bodyCtrl.text,
      );
      _speakerNotes[_slides[_idx].number] = _notesCtrl.text;
      _dirty = true;
    });
  }

  void _jumpToSlide(int target) {
    final clamped = target.clamp(0, _slides.length - 1);
    setState(() => _idx = clamped);
    _syncEditors();
    if (_pageCtrl.hasClients) {
      _pageCtrl.animateToPage(
        clamped,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  void _addSlide({bool duplicate = false}) {
    final base = _slides[_idx];
    final nextNum = _slides.length + 1;
    final newSlide = OfficeSlide(
      number: nextNum,
      xmlPath: 'ppt/slides/slide$nextNum.xml',
      title: duplicate ? '${base.title} (Copy)' : 'Slide $nextNum',
      body: duplicate ? base.body : '',
    );
    setState(() {
      _slides.insert(_idx + 1, newSlide);
      _idx = _idx + 1;
      _dirty = true;
    });
    _syncEditors();
  }

  void _moveSlide(int delta) {
    final target = _idx + delta;
    if (target < 0 || target >= _slides.length) return;
    setState(() {
      final tmp = _slides.removeAt(_idx);
      _slides.insert(target, tmp);
      _idx = target;
      _dirty = true;
    });
  }

  void _togglePresent() {
    setState(() {
      _presenting = !_presenting;
      _laserMode = false;
      _laserPos = null;
      _presentSeconds = 0;
    });
    _presentTimer?.cancel();
    if (_presenting) {
      _presentTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _presentSeconds++);
      });
    }
  }

  Future<void> _save(AppStrings t) async {
    if (_saving || _isLegacy) return;
    final mode = await showSaveOriginalOrDuplicateDialog(context, strings: t);
    if (mode == SaveTargetMode.cancel || !mounted) return;
    setState(() => _saving = true);
    try {
      final bytes = _originalBytes != null
          ? OfficeZipCodec.writePptxSlides(_originalBytes!, _slides)
          : Uint8List.fromList(
              utf8.encode(
                _slides.map((s) => '# ${s.title}\n${s.body}').join('\n\n---\n\n'),
              ),
            );
      final res = await saveEditedMediaBytes(
        context,
        strings: t,
        item: widget.item,
        bytes: bytes,
        mode: mode,
        suggestedFileName: widget.item.name,
      );
      if (res.saved && mounted) {
        setState(() => _dirty = false);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _formatClock(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final theme = _kSlideThemes[_themeIdx];

    if (_presenting) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: _laserMode
                    ? (d) => setState(() => _laserPos = d.localPosition)
                    : null,
                onPanEnd:
                    _laserMode ? (_) => setState(() => _laserPos = null) : null,
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: _slides.length,
                  onPageChanged: (i) => setState(() => _idx = i),
                  itemBuilder: (_, i) {
                    final s = _slides[i];
                    return Container(
                      margin: const EdgeInsets.all(14),
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: theme.bg,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(height: 5, width: 72, color: theme.accent),
                          const SizedBox(height: 16),
                          Text(
                            s.title,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: theme.fg,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Expanded(
                            child: SingleChildScrollView(
                              child: Text(
                                s.body,
                                style: TextStyle(
                                  fontSize: 18,
                                  height: 1.6,
                                  color: theme.fg.withValues(alpha: 0.9),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (_laserPos != null)
                Positioned(
                  left: _laserPos!.dx - 11,
                  top: _laserPos!.dy - 11,
                  child: IgnorePointer(
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: Colors.redAccent,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.redAccent.withValues(alpha: 0.8),
                            blurRadius: 14,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: 10,
                left: 14,
                right: 14,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${_idx + 1}/${_slides.length}  •  ${_formatClock(_presentSeconds)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor:
                            _laserMode ? Colors.redAccent : Colors.black54,
                      ),
                      tooltip: t.proLaserPointer,
                      icon: const Icon(Icons.lens_rounded, size: 18),
                      onPressed: () => setState(() => _laserMode = !_laserMode),
                    ),
                    const SizedBox(width: 6),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                      ),
                      icon: const Icon(Icons.close_rounded),
                      onPressed: _togglePresent,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await confirmDiscardUnsavedChanges(context, strings: t);
        if (ok && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: headerBg,
          foregroundColor: Colors.white,
          title: Text(
            widget.item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          actions: [
            if (!_isLegacy) ...[
              IconButton(
                tooltip: t.anyFilePresentMode,
                icon: const Icon(Icons.play_arrow_rounded, size: 24),
                onPressed: _togglePresent,
              ),
              IconButton(
                tooltip: t.anyFileSaveChanges,
                onPressed: _saving ? null : () => unawaited(_save(t)),
                icon: const Icon(Icons.save_rounded),
              ),
            ],
            PopupMenuButton<String>(
              onSelected: (act) async {
                if (act == 'star') {
                  final m = await confirmUnstarAndToggle(
                    context,
                    strings: t,
                    itemKey: widget.item.stableKey,
                    currentlyStarred: _isStarred,
                  );
                  if (m != null && mounted) {
                    setState(() => _isStarred = m.isStarred);
                  }
                } else if (act == 'pdf') {
                  final ok = await StudioPdfExport.exportSlideDeck(
                    title: widget.item.name,
                    slides: _slides,
                    themeHex: theme.bg.toARGB32(),
                    accentHex: theme.accent.toARGB32(),
                  );
                  if (context.mounted) {
                    showTopForegroundNotice(
                      context,
                      message: ok
                          ? t.anyFileExportedToDownloads
                          : t.anyFileSaveFailed,
                      textDirection: t.textDirection,
                    );
                  }
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'star',
                  child: Text(_isStarred ? t.mediaTabStarred : 'Star'),
                ),
                if (!_isLegacy)
                  PopupMenuItem(value: 'pdf', child: Text(t.anyFileExportPdf)),
              ],
            ),
          ],
        ),
        body: _isLegacy
            ? _LegacyOfficeFallbackView(item: widget.item, strings: t)
            : _loading
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    children: [
                      // PowerPoint Action Bar
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        color: isDark
                            ? const Color(0xFF1F1612)
                            : const Color(0xFFFFF7ED),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ActionChip(
                                avatar: const Icon(Icons.add_box_outlined, size: 16),
                                label: Text(t.proAddSlide,
                                    style: const TextStyle(fontSize: 11.5)),
                                onPressed: _addSlide,
                              ),
                              const SizedBox(width: 6),
                              ActionChip(
                                avatar: const Icon(Icons.copy_rounded, size: 15),
                                label: Text(t.proDuplicateSlide,
                                    style: const TextStyle(fontSize: 11.5)),
                                onPressed: () => _addSlide(duplicate: true),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: t.proMoveLeft,
                                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                                onPressed: _idx > 0 ? () => _moveSlide(-1) : null,
                              ),
                              IconButton(
                                tooltip: t.proMoveRight,
                                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                                onPressed: _idx < _slides.length - 1
                                    ? () => _moveSlide(1)
                                    : null,
                              ),
                              IconButton(
                                tooltip: t.proDeleteSlide,
                                icon: const Icon(Icons.delete_outline_rounded,
                                    size: 18, color: Color(0xFFDC2626)),
                                onPressed: _slides.length <= 1
                                    ? null
                                    : () {
                                        setState(() {
                                          _slides.removeAt(_idx);
                                          _idx = _idx.clamp(
                                              0, _slides.length - 1);
                                          _dirty = true;
                                        });
                                        _syncEditors();
                                      },
                              ),
                              const SizedBox(width: 8),
                              for (int i = 0; i < _kSlideThemes.length; i++)
                                GestureDetector(
                                  onTap: () => setState(() => _themeIdx = i),
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    margin: const EdgeInsets.symmetric(
                                        horizontal: 3),
                                    decoration: BoxDecoration(
                                      color: _kSlideThemes[i].bg,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: _themeIdx == i
                                            ? _kSlideThemes[i].accent
                                            : Colors.grey,
                                        width: _themeIdx == i ? 3 : 1,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),

                      // Active slide editor canvas
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.all(14),
                          children: [
                            Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: theme.bg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: theme.accent.withValues(alpha: 0.45),
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.08),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    height: 4,
                                    width: 60,
                                    color: theme.accent,
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _titleCtrl,
                                    onChanged: (_) => _applyEditorToSlide(),
                                    style: TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w900,
                                      color: theme.fg,
                                    ),
                                    decoration: InputDecoration(
                                      hintText: t.proSlideTitleHint,
                                      hintStyle: TextStyle(
                                        color: theme.fg.withValues(alpha: 0.45),
                                      ),
                                      border: InputBorder.none,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _bodyCtrl,
                                    maxLines: 7,
                                    onChanged: (_) => _applyEditorToSlide(),
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 1.55,
                                      color: theme.fg.withValues(alpha: 0.92),
                                    ),
                                    decoration: InputDecoration(
                                      hintText: t.proSlideBodyHint,
                                      hintStyle: TextStyle(
                                        color: theme.fg.withValues(alpha: 0.45),
                                      ),
                                      border: InputBorder.none,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            // Speaker notes card
                            TextField(
                              controller: _notesCtrl,
                              maxLines: 3,
                              onChanged: (_) => _applyEditorToSlide(),
                              decoration: InputDecoration(
                                labelText: t.proSpeakerNotes,
                                prefixIcon: const Icon(Icons.speaker_notes_outlined),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Slide Thumbnails Rail
                      Container(
                        height: 86,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        color: isDark
                            ? const Color(0xFF141D19)
                            : const Color(0xFFF3F4F6),
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _slides.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final s = _slides[i];
                            final selected = i == _idx;
                            return InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _jumpToSlide(i),
                              child: Container(
                                width: 108,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: theme.bg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: selected
                                        ? theme.accent
                                        : Colors.grey.withValues(alpha: 0.4),
                                    width: selected ? 2.5 : 1,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${i + 1}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                        color: theme.accent,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      s.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: theme.fg,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
