import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/file_layer_prefs_service.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/ooxml_xlsx_engine.dart';
import '../services/spreadsheet_formula_engine.dart';
import '../services/studio_pdf_export.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/standalone_apps_sheet.dart';
import '../widgets/studio_canvas_controls.dart';
import '../widgets/web_pwa_widgets.dart';

enum _ExcelSelMode { cell, range, row, column }

class ExcelStudioScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;
  final Uint8List? initialBytes;
  final bool isNewUnsaved;
  final bool readOnly;

  const ExcelStudioScreen({
    super.key,
    required this.item,
    required this.initialMeta,
    this.initialBytes,
    this.isNewUnsaved = false,
    this.readOnly = false,
  });

  @override
  ConsumerState<ExcelStudioScreen> createState() => _ExcelStudioScreenState();
}

class _ExcelUndoState {
  final int sheetIndex;
  final XlsxSheetModel sheet;
  final int selRow;
  final int selCol;

  const _ExcelUndoState({
    required this.sheetIndex,
    required this.sheet,
    required this.selRow,
    required this.selCol,
  });
}

class _ExcelStudioScreenState extends ConsumerState<ExcelStudioScreen> {
  static const Color _accent = Color(0xFF047857);
  static const double _rowHeaderW = 42.0;
  static const double _colHeaderH = 30.0;
  static const double _defaultColW = 104.0;
  static const double _defaultRowH = 34.0;

  late MediaItemMeta _meta;
  OoxmlXlsxWorkbook? _workbook;
  bool _loading = true;
  bool _saving = false;
  bool _legacyFallback = false;
  bool _dirty = false;
  bool _showRibbon = true;
  bool _showFilterBar = false;
  String _filterQuery = '';
  int _filterCol = 0;

  int _sheetIndex = 0;
  int _selRow = 0;
  int _selCol = 0;
  int? _anchorRow;
  int? _anchorCol;
  _ExcelSelMode _selMode = _ExcelSelMode.cell;
  bool _isDraggingRangeGrip = false;
  double _gripAccumDx = 0.0;
  double _gripAccumDy = 0.0;
  int _gripOriginRow = 0;
  int _gripOriginCol = 0;
  List<List<String>> _clipboardGrid = const [];
  FileLayerPrefs _layerPrefs = const FileLayerPrefs();

  final TextEditingController _fxCtrl = TextEditingController();
  final FocusNode _fxFocus = FocusNode();
  final TextEditingController _filterCtrl = TextEditingController();

  final ScrollController _bodyVScroll = ScrollController();
  final ScrollController _bodyHScroll = ScrollController();
  final ScrollController _colHeaderHScroll = ScrollController();
  final ScrollController _rowHeaderVScroll = ScrollController();
  bool _syncingH = false;
  bool _syncingV = false;

  final List<_ExcelUndoState> _undoStack = [];
  final List<_ExcelUndoState> _redoStack = [];
  final Map<String, String> _evalCache = {};
  bool _cacheValid = false;

  static const List<String> _formulaChips = [
    '=SUM(',
    '=AVERAGE(',
    '=COUNT(',
    '=COUNTIF(',
    '=SUMIF(',
    '=MIN(',
    '=MAX(',
    '=IF(',
    '=IFERROR(',
    '=VLOOKUP(',
    '=ROUND(',
    '=TODAY()',
  ];

  static const List<(String label, String code)> _numFmtPresets = [
    ('General', 'General'),
    ('Integer (0)', '0'),
    ('Decimal (0.00)', '0.00'),
    ('Comma (#,##0)', '#,##0'),
    ('Currency (#,##0.00)', '#,##0.00'),
    ('INR (₹#,##0.00)', '₹#,##0.00'),
    ('USD (\$#,##0.00)', '\$#,##0.00'),
    ('Percent (0%)', '0%'),
    ('Percent (0.00%)', '0.00%'),
    ('Date (d-mmm-yy)', 'd-mmm-yy'),
    ('Text (@)', '@'),
  ];

  static const List<Color> _paletteColors = [
    Color(0xFF111827),
    Color(0xFF374151),
    Color(0xFF6B7280),
    Color(0xFFFFFFFF),
    Color(0xFFFEF3C7),
    Color(0xFFFDE68A),
    Color(0xFFDCFCE7),
    Color(0xFFA7F3D0),
    Color(0xFFDBEAFE),
    Color(0xFFBFDBFE),
    Color(0xFFFEE2E2),
    Color(0xFFFECACA),
    Color(0xFFF3E8FF),
    Color(0xFF047857),
    Color(0xFF1D4ED8),
    Color(0xFFB91C1C),
    Color(0xFFD97706),
    Color(0xFF6D28D9),
  ];

  XlsxSheetModel get _sheet => _workbook!.sheets[_sheetIndex];

  @override
  void initState() {
    super.initState();
    _meta = widget.initialMeta;
    _dirty = widget.isNewUnsaved;

    _bodyHScroll.addListener(() {
      if (_syncingH || !_colHeaderHScroll.hasClients) return;
      _syncingH = true;
      _colHeaderHScroll.jumpTo(_bodyHScroll.offset.clamp(0.0, _colHeaderHScroll.position.maxScrollExtent));
      _syncingH = false;
    });
    _colHeaderHScroll.addListener(() {
      if (_syncingH || !_bodyHScroll.hasClients) return;
      _syncingH = true;
      _bodyHScroll.jumpTo(_colHeaderHScroll.offset.clamp(0.0, _bodyHScroll.position.maxScrollExtent));
      _syncingH = false;
    });
    _bodyVScroll.addListener(() {
      if (_syncingV || !_rowHeaderVScroll.hasClients) return;
      _syncingV = true;
      _rowHeaderVScroll.jumpTo(_bodyVScroll.offset.clamp(0.0, _rowHeaderVScroll.position.maxScrollExtent));
      _syncingV = false;
    });
    _rowHeaderVScroll.addListener(() {
      if (_syncingV || !_bodyVScroll.hasClients) return;
      _syncingV = true;
      _bodyVScroll.jumpTo(_rowHeaderVScroll.offset.clamp(0.0, _bodyVScroll.position.maxScrollExtent));
      _syncingV = false;
    });

    _loadLayerPrefs();
    _loadWorkbook();
  }

  Future<void> _loadLayerPrefs() async {
    final loaded = await FileLayerPrefsService.instance.load(widget.item.stableKey);
    if (!mounted) return;
    setState(() => _layerPrefs = loaded);
  }

  Future<void> _saveLayerPrefs(FileLayerPrefs next) async {
    setState(() => _layerPrefs = next);
    await FileLayerPrefsService.instance.save(widget.item.stableKey, next);
  }

  bool _checkSheetUnlocked() {
    if (!_layerPrefs.sheetLocked) return true;
    showTopForegroundNotice(
      context,
      message: 'Sheet is locked. Unlock it in Layers.',
      textDirection: ref.read(stringsProvider).textDirection,
      icon: Icons.lock_rounded,
    );
    return false;
  }

  Future<void> _openLayersSheet() async {
    final wb = _workbook;
    if (wb == null) return;
    final hiddenRowCount = _layerPrefs.hiddenRows.length;
    final hiddenColCount = _layerPrefs.hiddenCols.length;
    final entries = <StudioLayerEntry>[
      StudioLayerEntry(
        id: 'sheet_lock',
        title: _layerPrefs.sheetLocked ? 'Sheet Locked (Read-Only)' : 'Sheet Unlocked (Editable)',
        subtitle: 'Tap lock icon to toggle edit protection',
        icon: _layerPrefs.sheetLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
        iconColor: _layerPrefs.sheetLocked ? const Color(0xFFD97706) : _accent,
        isLocked: _layerPrefs.sheetLocked,
        canHide: false,
        canLock: true,
        canReorder: false,
        canDelete: false,
      ),
      StudioLayerEntry(
        id: 'ribbon',
        title: 'Formatting Ribbon',
        subtitle: _showRibbon ? 'Visible' : 'Hidden',
        icon: Icons.view_compact_outlined,
        isHidden: !_showRibbon,
        canHide: true,
        canLock: false,
        canReorder: false,
        canDelete: false,
      ),
      StudioLayerEntry(
        id: 'freeze',
        title: 'Frozen Panes',
        subtitle: '${_sheet.freezeRows} row(s) · ${_sheet.freezeCols} col(s)',
        icon: Icons.push_pin_outlined,
        canHide: _sheet.freezeRows > 0 || _sheet.freezeCols > 0,
        canLock: false,
        canReorder: false,
        canDelete: false,
      ),
      StudioLayerEntry(
        id: 'merges',
        title: 'Merged Ranges',
        subtitle: '${_sheet.merges.length} merged region(s)',
        icon: Icons.merge_rounded,
        canHide: false,
        canLock: false,
        canReorder: false,
        canDelete: false,
      ),
      StudioLayerEntry(
        id: 'filter',
        title: 'Active Filter',
        subtitle: _showFilterBar
            ? (_filterQuery.trim().isEmpty ? 'Open (all rows)' : 'Filtering "${_filterQuery.trim()}"')
            : 'Off',
        icon: Icons.filter_alt_outlined,
        isHidden: !_showFilterBar,
        canHide: true,
        canLock: false,
        canReorder: false,
        canDelete: false,
      ),
      if (hiddenRowCount > 0)
        StudioLayerEntry(
          id: 'hidden_rows',
          title: 'Hidden Rows ($hiddenRowCount)',
          subtitle: 'Tap to unhide all hidden rows',
          icon: Icons.table_rows_outlined,
          isHidden: true,
          canHide: true,
          canLock: false,
          canReorder: false,
          canDelete: false,
        ),
      if (hiddenColCount > 0)
        StudioLayerEntry(
          id: 'hidden_cols',
          title: 'Hidden Columns ($hiddenColCount)',
          subtitle: 'Tap to unhide all hidden columns',
          icon: Icons.view_column_outlined,
          isHidden: true,
          canHide: true,
          canLock: false,
          canReorder: false,
          canDelete: false,
        ),
    ];

    await showUnifiedLayersSheet(
      context,
      title: '${_sheet.name} Layers',
      accent: _accent,
      entries: entries,
      onSelect: (id) {
        if (id == 'sheet_lock') {
          _saveLayerPrefs(_layerPrefs.copyWith(sheetLocked: !_layerPrefs.sheetLocked));
        } else if (id == 'ribbon') {
          setState(() => _showRibbon = !_showRibbon);
        } else if (id == 'freeze') {
          _pickFreezeMode();
        } else if (id == 'merges') {
          _mergeOrUnmergeDialog();
        } else if (id == 'filter') {
          setState(() => _showFilterBar = !_showFilterBar);
        } else if (id == 'hidden_rows') {
          _saveLayerPrefs(_layerPrefs.copyWith(hiddenRows: <int>{}));
        } else if (id == 'hidden_cols') {
          _saveLayerPrefs(_layerPrefs.copyWith(hiddenCols: <int>{}));
        }
      },
      onToggleHide: (id) {
        if (id == 'ribbon') {
          setState(() => _showRibbon = !_showRibbon);
        } else if (id == 'filter') {
          setState(() {
            _showFilterBar = !_showFilterBar;
            if (!_showFilterBar) {
              _filterQuery = '';
              _filterCtrl.clear();
            }
          });
        } else if (id == 'freeze') {
          if (!_checkSheetUnlocked()) return;
          setState(() {
            _sheet.freezeRows = 0;
            _sheet.freezeCols = 0;
            _sheet.dimsDirty = true;
            _dirty = true;
          });
        } else if (id == 'hidden_rows') {
          _saveLayerPrefs(_layerPrefs.copyWith(hiddenRows: <int>{}));
        } else if (id == 'hidden_cols') {
          _saveLayerPrefs(_layerPrefs.copyWith(hiddenCols: <int>{}));
        }
      },
      onToggleLock: (id) {
        if (id == 'sheet_lock') {
          _saveLayerPrefs(_layerPrefs.copyWith(sheetLocked: !_layerPrefs.sheetLocked));
        }
      },
    );
  }

  @override
  void dispose() {
    _fxCtrl.dispose();
    _fxFocus.dispose();
    _filterCtrl.dispose();
    _bodyVScroll.dispose();
    _bodyHScroll.dispose();
    _colHeaderHScroll.dispose();
    _rowHeaderVScroll.dispose();
    super.dispose();
  }

  Future<void> _loadWorkbook() async {
    final ext = widget.item.effectiveExtension.toLowerCase();
    if (ext == 'xls') {
      if (mounted) {
        setState(() {
          _legacyFallback = true;
          _loading = false;
        });
      }
      return;
    }

    try {
      Uint8List? bytes = widget.initialBytes;
      bytes ??= await MediaLibraryBridge.instance.readFileBytes(
        filePath: widget.item.path,
        contentUri: widget.item.contentUri,
      );
      final OoxmlXlsxWorkbook wb;
      if (bytes == null || bytes.isEmpty) {
        wb = OoxmlXlsxWorkbook.blank();
      } else if (ext == 'csv' || ext == 'tsv') {
        wb = OoxmlXlsxWorkbook.parseCsv(bytes);
      } else {
        wb = OoxmlXlsxWorkbook.parseXlsx(bytes);
      }
      if (!mounted) return;
      setState(() {
        _workbook = wb;
        _sheetIndex = 0;
        _selRow = 0;
        _selCol = 0;
        _cacheValid = false;
        _loading = false;
      });
      _syncFormulaBar();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _workbook = OoxmlXlsxWorkbook.blank();
        _loading = false;
      });
      _syncFormulaBar();
    }
  }

  void _invalidateCache() {
    _cacheValid = false;
    _evalCache.clear();
  }

  String _evalCell(int r, int c) {
    final wb = _workbook;
    if (wb == null) return '';
    if (!_cacheValid) {
      _evalCache.clear();
      _cacheValid = true;
    }
    final key = '$_sheetIndex:$r:$c';
    final cached = _evalCache[key];
    if (cached != null) return cached;
    final sheet = _sheet;
    if (r < 0 || r >= sheet.rows.length || c < 0 || c >= sheet.rows[r].length) {
      return '';
    }
    final raw = sheet.rows[r][c];
    final String evaluated;
    if (raw.startsWith('=') && raw.length > 1) {
      evaluated = SpreadsheetFormulaEngine.evaluateWorkbookCell(
        wb.sheetsByName,
        sheet.name,
        sheet.rows,
        r,
        c,
      );
    } else {
      evaluated = raw;
    }
    _evalCache[key] = evaluated;
    return evaluated;
  }

  String _displayCell(int r, int c) {
    final wb = _workbook;
    if (wb == null) return '';
    final eval = _evalCell(r, c);
    final style = wb.styleFor(_sheet, r, c);
    if (style.numFmtCode.isNotEmpty && style.numFmtCode != 'General') {
      return SpreadsheetFormulaEngine.formatWithNumFmt(eval, style.numFmtCode);
    }
    return eval;
  }

  void _syncFormulaBar() {
    if (_workbook == null) return;
    final s = _sheet;
    if (_selRow < s.rows.length && _selCol < s.rows[_selRow].length) {
      _fxCtrl.text = s.rows[_selRow][_selCol];
    } else {
      _fxCtrl.text = '';
    }
    _fxCtrl.selection = TextSelection.collapsed(offset: _fxCtrl.text.length);
  }

  void _pushUndo() {
    if (_workbook == null) return;
    _undoStack.add(_ExcelUndoState(
      sheetIndex: _sheetIndex,
      sheet: _sheet.deepCopy(),
      selRow: _selRow,
      selCol: _selCol,
    ));
    if (_undoStack.length > 35) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty || _workbook == null) return;
    final current = _ExcelUndoState(
      sheetIndex: _sheetIndex,
      sheet: _sheet.deepCopy(),
      selRow: _selRow,
      selCol: _selCol,
    );
    _redoStack.add(current);
    final prev = _undoStack.removeLast();
    setState(() {
      _sheetIndex = prev.sheetIndex.clamp(0, _workbook!.sheets.length - 1);
      _workbook!.sheets[_sheetIndex] = prev.sheet;
      _selRow = prev.selRow;
      _selCol = prev.selCol;
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  void _redo() {
    if (_redoStack.isEmpty || _workbook == null) return;
    _undoStack.add(_ExcelUndoState(
      sheetIndex: _sheetIndex,
      sheet: _sheet.deepCopy(),
      selRow: _selRow,
      selCol: _selCol,
    ));
    final next = _redoStack.removeLast();
    setState(() {
      _sheetIndex = next.sheetIndex.clamp(0, _workbook!.sheets.length - 1);
      _workbook!.sheets[_sheetIndex] = next.sheet;
      _selRow = next.selRow;
      _selCol = next.selCol;
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  void _ensureCellExists(int r, int c) {
    final s = _sheet;
    while (s.rows.length <= r) {
      final cols = s.rows.isNotEmpty ? s.rows[0].length : 4;
      s.rows.add(List<String>.filled(cols, ''));
    }
    if (c >= s.rows[r].length) {
      for (final row in s.rows) {
        while (row.length <= c) {
          row.add('');
        }
      }
    }
  }

  void _commitFormulaBar({bool moveDown = false}) {
    if (_workbook == null) return;
    if (!_checkSheetUnlocked()) return;
    final val = _fxCtrl.text;
    _pushUndo();
    setState(() {
      _ensureCellExists(_selRow, _selCol);
      _sheet.rows[_selRow][_selCol] = val;
      _sheet.markCellDirty(_selRow, _selCol);
      _dirty = true;
      _invalidateCache();
      if (moveDown) {
        _selRow++;
        _ensureCellExists(_selRow, _selCol);
      }
    });
    if (moveDown) _syncFormulaBar();
  }

  void _selectCell(int r, int c, {bool extendRange = false}) {
    final m = _findMerge(r, c);
    if (m != null && !extendRange) {
      r = m.startRow;
      c = m.startCol;
    }
    setState(() {
      if (extendRange) {
        _anchorRow ??= _selRow;
        _anchorCol ??= _selCol;
        _selMode = _ExcelSelMode.range;
      } else {
        _anchorRow = null;
        _anchorCol = null;
        _selMode = _ExcelSelMode.cell;
      }
      _selRow = r;
      _selCol = c;
    });
    _syncFormulaBar();
  }

  void _selectEntireRow(int r) {
    final maxCol = math.max(0, _colCount - 1);
    setState(() {
      _anchorRow = r;
      _selRow = r;
      _anchorCol = 0;
      _selCol = maxCol;
      _selMode = _ExcelSelMode.row;
    });
    _syncFormulaBar();
  }

  void _selectEntireCol(int c) {
    final maxRow = math.max(0, _sheet.rows.length - 1);
    setState(() {
      _anchorCol = c;
      _selCol = c;
      _anchorRow = 0;
      _selRow = maxRow;
      _selMode = _ExcelSelMode.column;
    });
    _syncFormulaBar();
  }

  void _copySelection() {
    final (r1, c1, r2, c2) = _selectedBounds();
    final rows = <List<String>>[];
    for (int r = r1; r <= r2; r++) {
      final line = <String>[];
      for (int c = c1; c <= c2; c++) {
        line.add(r < _sheet.rows.length && c < _sheet.rows[r].length ? _sheet.rows[r][c] : '');
      }
      rows.add(line);
    }
    setState(() => _clipboardGrid = rows);
    showTopForegroundNotice(
      context,
      message: 'Copied ${rows.length}×${rows.isNotEmpty ? rows.first.length : 0} cells',
      textDirection: ref.read(stringsProvider).textDirection,
      icon: Icons.content_copy_rounded,
    );
  }

  void _cutSelection() {
    if (!_checkSheetUnlocked()) return;
    _copySelection();
    _clearSelectedValues();
  }

  void _pasteClipboard() {
    if (!_checkSheetUnlocked()) return;
    if (_clipboardGrid.isEmpty) {
      showTopForegroundNotice(
        context,
        message: 'Clipboard is empty. Copy cells first.',
        textDirection: ref.read(stringsProvider).textDirection,
        icon: Icons.content_paste_rounded,
      );
      return;
    }
    final (r1, c1, _, _) = _selectedBounds();
    _pushUndo();
    setState(() {
      for (int dr = 0; dr < _clipboardGrid.length; dr++) {
        for (int dc = 0; dc < _clipboardGrid[dr].length; dc++) {
          final tr = r1 + dr;
          final tc = c1 + dc;
          _ensureCellExists(tr, tc);
          _sheet.rows[tr][tc] = _clipboardGrid[dr][dc];
          _sheet.markCellDirty(tr, tc);
        }
      }
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  void _clearSelectedValues() {
    if (!_checkSheetUnlocked()) return;
    final (r1, c1, r2, c2) = _selectedBounds();
    _pushUndo();
    setState(() {
      for (int r = r1; r <= r2; r++) {
        for (int c = c1; c <= c2; c++) {
          if (r < _sheet.rows.length && c < _sheet.rows[r].length) {
            _sheet.rows[r][c] = '';
            _sheet.markCellDirty(r, c);
          }
        }
      }
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  void _clearSelectedFormat() {
    if (!_checkSheetUnlocked()) return;
    final (r1, c1, r2, c2) = _selectedBounds();
    _pushUndo();
    setState(() {
      for (int r = r1; r <= r2; r++) {
        for (int c = c1; c <= c2; c++) {
          _sheet.styleOverrides.remove('$r:$c');
          _sheet.markCellDirty(r, c);
        }
      }
      _dirty = true;
    });
  }

  void _autoFillDown() {
    if (!_checkSheetUnlocked()) return;
    final (r1, c1, r2, c2) = _selectedBounds();
    if (r2 <= r1) return;
    _pushUndo();
    setState(() {
      for (int c = c1; c <= c2; c++) {
        final v0 = r1 < _sheet.rows.length && c < _sheet.rows[r1].length ? _sheet.rows[r1][c] : '';
        final v1 = (r1 + 1) < _sheet.rows.length && c < _sheet.rows[r1 + 1].length ? _sheet.rows[r1 + 1][c] : '';
        final n0 = double.tryParse(v0.replaceAll(',', '').trim());
        final n1 = v1.isNotEmpty ? double.tryParse(v1.replaceAll(',', '').trim()) : null;
        final double? step = (n0 != null && n1 != null && r2 - r1 >= 2) ? (n1 - n0) : null;
        for (int r = r1 + 1; r <= r2; r++) {
          _ensureCellExists(r, c);
          if (step != null && n0 != null) {
            final nextVal = n0 + step * (r - r1);
            _sheet.rows[r][c] = _fmtStat(nextVal);
          } else {
            _sheet.rows[r][c] = v0;
          }
          _sheet.markCellDirty(r, c);
        }
      }
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  void _autoFillRight() {
    if (!_checkSheetUnlocked()) return;
    final (r1, c1, r2, c2) = _selectedBounds();
    if (c2 <= c1) return;
    _pushUndo();
    setState(() {
      for (int r = r1; r <= r2; r++) {
        final v0 = r < _sheet.rows.length && c1 < _sheet.rows[r].length ? _sheet.rows[r][c1] : '';
        final v1 = r < _sheet.rows.length && (c1 + 1) < _sheet.rows[r].length ? _sheet.rows[r][c1 + 1] : '';
        final n0 = double.tryParse(v0.replaceAll(',', '').trim());
        final n1 = v1.isNotEmpty ? double.tryParse(v1.replaceAll(',', '').trim()) : null;
        final double? step = (n0 != null && n1 != null && c2 - c1 >= 2) ? (n1 - n0) : null;
        for (int c = c1 + 1; c <= c2; c++) {
          _ensureCellExists(r, c);
          if (step != null && n0 != null) {
            final nextVal = n0 + step * (c - c1);
            _sheet.rows[r][c] = _fmtStat(nextVal);
          } else {
            _sheet.rows[r][c] = v0;
          }
          _sheet.markCellDirty(r, c);
        }
      }
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  void _hideSelectedRows() {
    final (r1, _, r2, _) = _selectedBounds();
    final next = Set<int>.from(_layerPrefs.hiddenRows);
    for (int r = r1; r <= r2; r++) {
      next.add(r);
    }
    _saveLayerPrefs(_layerPrefs.copyWith(hiddenRows: next));
    setState(() => _selMode = _ExcelSelMode.cell);
  }

  void _hideSelectedCols() {
    final (_, c1, _, c2) = _selectedBounds();
    final next = Set<int>.from(_layerPrefs.hiddenCols);
    for (int c = c1; c <= c2; c++) {
      next.add(c);
    }
    _saveLayerPrefs(_layerPrefs.copyWith(hiddenCols: next));
    setState(() => _selMode = _ExcelSelMode.cell);
  }

  XlsxMergeRange? _findMerge(int r, int c) {
    for (final m in _sheet.merges) {
      if (m.contains(r, c)) return m;
    }
    return null;
  }

  (int r1, int c1, int r2, int c2) _selectedBounds() {
    final r1 = _anchorRow != null ? math.min(_anchorRow!, _selRow) : _selRow;
    final r2 = _anchorRow != null ? math.max(_anchorRow!, _selRow) : _selRow;
    final c1 = _anchorCol != null ? math.min(_anchorCol!, _selCol) : _selCol;
    final c2 = _anchorCol != null ? math.max(_anchorCol!, _selCol) : _selCol;
    return (r1, c1, r2, c2);
  }

  void _applyStyleToSelection(XlsxCellStyle Function(XlsxCellStyle current) updater) {
    final wb = _workbook;
    if (wb == null) return;
    if (!_checkSheetUnlocked()) return;
    final (r1, c1, r2, c2) = _selectedBounds();
    _pushUndo();
    setState(() {
      for (int r = r1; r <= r2; r++) {
        for (int c = c1; c <= c2; c++) {
          _ensureCellExists(r, c);
          final cur = wb.styleFor(_sheet, r, c);
          _sheet.styleOverrides['$r:$c'] = updater(cur);
          _sheet.markCellDirty(r, c);
        }
      }
      _dirty = true;
    });
  }

  double _colWidth(int c) => _sheet.colWidths[c] ?? _defaultColW;
  double _rowHeight(int r) => _sheet.rowHeights[r] ?? _defaultRowH;

  int get _colCount {
    int maxC = 4;
    for (final r in _sheet.rows) {
      if (r.length > maxC) maxC = r.length;
    }
    return maxC;
  }

  List<int> _visibleColIndices() {
    final total = _colCount;
    if (_layerPrefs.hiddenCols.isEmpty) {
      return List<int>.generate(total, (i) => i);
    }
    final out = <int>[];
    for (int c = 0; c < total; c++) {
      if (!_layerPrefs.hiddenCols.contains(c)) out.add(c);
    }
    return out.isEmpty ? [0] : out;
  }

  List<int> _visibleRowIndices() {
    final total = _sheet.rows.length;
    final hasFilter = _showFilterBar && _filterQuery.trim().isNotEmpty;
    final q = hasFilter ? _filterQuery.trim().toLowerCase() : '';
    final out = <int>[];
    for (int r = 0; r < total; r++) {
      if (_layerPrefs.hiddenRows.contains(r)) continue;
      if (hasFilter && r > 0) {
        final row = _sheet.rows[r];
        final cellVal = _filterCol < row.length ? _evalCell(r, _filterCol).toLowerCase() : '';
        if (!cellVal.contains(q)) continue;
      }
      out.add(r);
    }
    return out.isEmpty ? [0] : out;
  }

  ({int count, double sum, double avg, double minVal, double maxVal}) _selectionStats() {
    final (r1, c1, r2, c2) = _selectedBounds();
    int count = 0;
    double sum = 0;
    double minVal = double.infinity;
    double maxVal = double.negativeInfinity;
    for (int r = r1; r <= r2; r++) {
      for (int c = c1; c <= c2; c++) {
        final n = double.tryParse(_evalCell(r, c).replaceAll(',', '').trim());
        if (n != null && n.isFinite) {
          count++;
          sum += n;
          if (n < minVal) minVal = n;
          if (n > maxVal) maxVal = n;
        }
      }
    }
    return (
      count: count,
      sum: sum,
      avg: count > 0 ? sum / count : 0.0,
      minVal: count > 0 ? minVal : 0.0,
      maxVal: count > 0 ? maxVal : 0.0,
    );
  }

  Future<void> _pickColor({
    required String title,
    required bool isBg,
  }) async {
    final selected = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final color in _paletteColors)
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => Navigator.pop(ctx, color.toARGB32()),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.grey.shade400),
                  ),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, -1),
            child: const Text('Clear'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (selected == null) return;
    if (selected == -1) {
      _applyStyleToSelection(
        (s) => isBg ? s.copyWith(clearBgColor: true) : s.copyWith(clearTextColor: true),
      );
    } else {
      _applyStyleToSelection(
        (s) => isBg ? s.copyWith(bgColor: selected) : s.copyWith(textColor: selected),
      );
    }
  }

  Future<void> _pickBorders() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(ref.read(stringsProvider).officeBordersLabel),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'all'),
            child: const Text('All Borders'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'bottom'),
            child: const Text('Bottom Border'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'top'),
            child: const Text('Top Border'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'none'),
            child: const Text('Clear Borders'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    _applyStyleToSelection((s) {
      switch (choice) {
        case 'all':
          return s.copyWith(borderTop: true, borderRight: true, borderBottom: true, borderLeft: true, borderColor: 0xFF6B7280);
        case 'bottom':
          return s.copyWith(borderBottom: true, borderColor: 0xFF374151);
        case 'top':
          return s.copyWith(borderTop: true, borderColor: 0xFF374151);
        default:
          return s.copyWith(borderTop: false, borderRight: false, borderBottom: false, borderLeft: false);
      }
    });
  }

  Future<void> _pickNumFmt() async {
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(ref.read(stringsProvider).officeNumFmtLabel),
        children: [
          for (final p in _numFmtPresets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, p.$2),
              child: Text(p.$1),
            ),
        ],
      ),
    );
    if (code == null) return;
    _applyStyleToSelection((s) => s.copyWith(numFmtCode: code));
  }

  Future<void> _pickFreezeMode() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(ref.read(stringsProvider).officeFreezeLabel),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'none'),
            child: const Text('Unfreeze All'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'row1'),
            child: const Text('Freeze Top Row'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'col1'),
            child: const Text('Freeze First Column'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'here'),
            child: Text('Freeze Up to ${SpreadsheetFormulaEngine.colLabel(_selCol)}${_selRow + 1}'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    _pushUndo();
    setState(() {
      switch (choice) {
        case 'row1':
          _sheet.freezeRows = 1;
          _sheet.freezeCols = 0;
          break;
        case 'col1':
          _sheet.freezeRows = 0;
          _sheet.freezeCols = 1;
          break;
        case 'here':
          _sheet.freezeRows = _selRow;
          _sheet.freezeCols = _selCol;
          break;
        default:
          _sheet.freezeRows = 0;
          _sheet.freezeCols = 0;
      }
      _sheet.freezeDirty = true;
      _dirty = true;
    });
  }

  Future<void> _mergeOrUnmergeDialog() async {
    final strings = ref.read(stringsProvider);
    final existing = _findMerge(_selRow, _selCol);
    if (existing != null) {
      _pushUndo();
      setState(() {
        _sheet.merges.remove(existing);
        _sheet.mergesDirty = true;
        _dirty = true;
      });
      return;
    }
    final (r1, c1, r2, c2) = _selectedBounds();
    if (r2 > r1 || c2 > c1) {
      _pushUndo();
      setState(() {
        _sheet.merges.add(XlsxMergeRange(startRow: r1, startCol: c1, endRow: r2, endCol: c2));
        _sheet.mergesDirty = true;
        _dirty = true;
      });
      return;
    }
    final startRef = '${SpreadsheetFormulaEngine.colLabel(_selCol)}${_selRow + 1}';
    final endDefault = '${SpreadsheetFormulaEngine.colLabel(_selCol + 1)}${_selRow + 1}';
    final ctrl = TextEditingController(text: '$startRef:$endDefault');
    final refText = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.officeMergeLabel),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Range (e.g. A1:C1)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(strings.officeMergeLabel)),
        ],
      ),
    );
    ctrl.dispose();
    if (refText == null) return;
    final parsed = XlsxMergeRange.parse(refText.trim());
    if (parsed == null) return;
    _pushUndo();
    setState(() {
      _sheet.merges.removeWhere((m) =>
          m.startRow <= parsed.endRow &&
          m.endRow >= parsed.startRow &&
          m.startCol <= parsed.endCol &&
          m.endCol >= parsed.startCol);
      _sheet.merges.add(parsed);
      _sheet.mergesDirty = true;
      _dirty = true;
    });
  }

  void _addRow() {
    if (!_checkSheetUnlocked()) return;
    _pushUndo();
    setState(() {
      final cols = _colCount;
      final insertAt = (_selRow + 1).clamp(0, _sheet.rows.length);
      _sheet.rows.insert(insertAt, List<String>.filled(cols, ''));
      for (int r = insertAt; r < _sheet.rows.length; r++) {
        for (int c = 0; c < _sheet.rows[r].length; c++) {
          _sheet.markCellDirty(r, c);
        }
      }
      _dirty = true;
      _invalidateCache();
    });
  }

  void _deleteRow() {
    if (!_checkSheetUnlocked()) return;
    if (_sheet.rows.length <= 1) return;
    _pushUndo();
    setState(() {
      final idx = _selRow.clamp(0, _sheet.rows.length - 1);
      _sheet.rows.removeAt(idx);
      for (int r = idx; r < _sheet.rows.length; r++) {
        for (int c = 0; c < _sheet.rows[r].length; c++) {
          _sheet.markCellDirty(r, c);
        }
      }
      _selRow = _selRow.clamp(0, _sheet.rows.length - 1);
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  void _addCol() {
    if (!_checkSheetUnlocked()) return;
    _pushUndo();
    setState(() {
      final insertAt = (_selCol + 1).clamp(0, _colCount);
      for (int r = 0; r < _sheet.rows.length; r++) {
        while (_sheet.rows[r].length < insertAt) {
          _sheet.rows[r].add('');
        }
        _sheet.rows[r].insert(insertAt, '');
        for (int c = insertAt; c < _sheet.rows[r].length; c++) {
          _sheet.markCellDirty(r, c);
        }
      }
      _dirty = true;
      _invalidateCache();
    });
  }

  void _deleteCol() {
    if (!_checkSheetUnlocked()) return;
    if (_colCount <= 1) return;
    _pushUndo();
    setState(() {
      final idx = _selCol.clamp(0, _colCount - 1);
      for (int r = 0; r < _sheet.rows.length; r++) {
        if (idx < _sheet.rows[r].length) {
          _sheet.rows[r].removeAt(idx);
          for (int c = idx; c < _sheet.rows[r].length; c++) {
            _sheet.markCellDirty(r, c);
          }
        }
      }
      _selCol = _selCol.clamp(0, math.max(0, _colCount - 1));
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  void _sortByColumn({required bool ascending}) {
    if (!_checkSheetUnlocked()) return;
    if (_sheet.rows.length <= 2) return;
    _pushUndo();
    setState(() {
      final header = _sheet.rows.first;
      final body = _sheet.rows.sublist(1);
      body.sort((a, b) {
        final av = _selCol < a.length ? a[_selCol] : '';
        final bv = _selCol < b.length ? b[_selCol] : '';
        final an = double.tryParse(av.replaceAll(',', ''));
        final bn = double.tryParse(bv.replaceAll(',', ''));
        final cmp = (an != null && bn != null)
            ? an.compareTo(bn)
            : av.toLowerCase().compareTo(bv.toLowerCase());
        return ascending ? cmp : -cmp;
      });
      _sheet.rows = [header, ...body];
      for (int r = 1; r < _sheet.rows.length; r++) {
        for (int c = 0; c < _sheet.rows[r].length; c++) {
          _sheet.markCellDirty(r, c);
        }
      }
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  Future<void> _showFindReplace() async {
    final strings = ref.read(stringsProvider);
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
              decoration: InputDecoration(labelText: strings.proFindHint, border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: repCtrl,
              decoration: InputDecoration(labelText: strings.proReplaceHint, border: const OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(strings.closeLabel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _accent),
            onPressed: () {
              final q = findCtrl.text;
              final rep = repCtrl.text;
              if (q.isNotEmpty) {
                _pushUndo();
                int replaced = 0;
                setState(() {
                  for (int r = 0; r < _sheet.rows.length; r++) {
                    for (int c = 0; c < _sheet.rows[r].length; c++) {
                      final cur = _sheet.rows[r][c];
                      if (cur.contains(q)) {
                        _sheet.rows[r][c] = cur.replaceAll(q, rep);
                        _sheet.markCellDirty(r, c);
                        replaced++;
                      }
                    }
                  }
                  if (replaced > 0) {
                    _dirty = true;
                    _invalidateCache();
                  }
                });
                _syncFormulaBar();
                if (context.mounted) {
                  showTopForegroundNotice(
                    context,
                    message: 'Replaced $replaced cell(s)',
                    textDirection: strings.textDirection,
                  );
                }
              }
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

  Future<void> _showQuickChart() async {
    final labels = <String>[];
    final values = <double>[];
    final labelCol = _selCol > 0 ? 0 : (_colCount > 1 ? 1 : 0);
    for (int r = 1; r < _sheet.rows.length; r++) {
      final n = double.tryParse(_evalCell(r, _selCol).replaceAll(',', '').trim());
      if (n != null && n.isFinite) {
        final lbl = labelCol == _selCol ? 'R${r + 1}' : _evalCell(r, labelCol);
        labels.add(lbl.isEmpty ? 'R${r + 1}' : lbl);
        values.add(n);
      }
      if (values.length >= 24) break;
    }
    final title = _sheet.rows.isNotEmpty && _selCol < _sheet.rows.first.length
        ? _evalCell(0, _selCol)
        : SpreadsheetFormulaEngine.colLabel(_selCol);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title.isEmpty ? 'Column Chart' : title),
        content: SizedBox(
          width: 340,
          height: 240,
          child: values.isEmpty
              ? const Center(child: Text('Select a column containing numbers to visualize.'))
              : Column(
                  children: [
                    Expanded(
                      child: CustomPaint(
                        size: const Size(double.infinity, double.infinity),
                        painter: _SimpleBarChartPainter(values: values, color: _accent),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 22,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: labels.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) => Text(
                          '${labels[i]}: ${values[i].toStringAsFixed(values[i] == values[i].roundToDouble() ? 0 : 1)}',
                          style: const TextStyle(fontSize: 10.5),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _showColumnMenu(int col) async {
    final ctrl = TextEditingController(text: _colWidth(col).round().toString());
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Column ${SpreadsheetFormulaEngine.colLabel(col)}'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'sort_asc'),
            child: const Text('Sort A → Z / Low → High'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'sort_desc'),
            child: const Text('Sort Z → A / High → Low'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'width'),
            child: const Text('Set Column Width (px)'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'filter'),
            child: const Text('Filter This Column'),
          ),
        ],
      ),
    );
    if (action == null) {
      ctrl.dispose();
      return;
    }
    setState(() => _selCol = col);
    if (action == 'sort_asc') {
      _sortByColumn(ascending: true);
    } else if (action == 'sort_desc') {
      _sortByColumn(ascending: false);
    } else if (action == 'filter') {
      setState(() {
        _filterCol = col;
        _showFilterBar = true;
      });
    } else if (action == 'width' && mounted) {
      final wStr = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Column ${SpreadsheetFormulaEngine.colLabel(col)} Width'),
          content: TextField(
            controller: ctrl,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: const InputDecoration(suffixText: 'px', border: OutlineInputBorder()),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Apply')),
          ],
        ),
      );
      final parsed = double.tryParse(wStr ?? '');
      if (parsed != null && parsed >= 48 && parsed <= 420) {
        setState(() {
          _sheet.colWidths[col] = parsed;
          _sheet.dimsDirty = true;
          _dirty = true;
        });
      }
    }
    ctrl.dispose();
  }

  Future<void> _addSheet() async {
    final wb = _workbook;
    if (wb == null) return;
    final name = await showMediaRenameDialog(
      context,
      strings: ref.read(stringsProvider),
      title: 'New Sheet',
      currentName: 'Sheet${wb.sheets.length + 1}',
    );
    if (name == null) return;
    setState(() {
      wb.addSheet(name);
      _sheetIndex = wb.sheets.length - 1;
      _selRow = 0;
      _selCol = 0;
      _dirty = true;
      _invalidateCache();
    });
    _syncFormulaBar();
  }

  Future<void> _sheetTabOptions(int index) async {
    final wb = _workbook;
    if (wb == null) return;
    final strings = ref.read(stringsProvider);
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(wb.sheets[index].name),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'rename'),
            child: Text(strings.officeRenameSheetLabel),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'dup'),
            child: Text(strings.officeDuplicateSheetLabel),
          ),
          if (wb.sheets.length > 1)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'del'),
              child: Text(strings.officeDeleteSheetLabel, style: const TextStyle(color: Colors.redAccent)),
            ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'rename') {
      final newName = await showMediaRenameDialog(
        context,
        strings: strings,
        title: strings.officeRenameSheetLabel,
        currentName: wb.sheets[index].name,
      );
      if (newName == null) return;
      setState(() {
        wb.sheets[index].name = newName;
        wb.structureDirty = true;
        _dirty = true;
      });
    } else if (action == 'dup') {
      final src = wb.sheets[index];
      final added = wb.addSheet('${src.name} Copy');
      added.rows = src.rows.map((r) => List<String>.from(r)).toList();
      added.colWidths = Map<int, double>.from(src.colWidths);
      added.merges = List<XlsxMergeRange>.from(src.merges);
      added.styleOverrides = Map<String, XlsxCellStyle>.from(src.styleOverrides);
      added.cellStyleIdx = Map<String, int>.from(src.cellStyleIdx);
      added.mergesDirty = src.merges.isNotEmpty;
      added.dimsDirty = src.colWidths.isNotEmpty;
      setState(() {
        _sheetIndex = wb.sheets.length - 1;
        _dirty = true;
        _invalidateCache();
      });
      _syncFormulaBar();
    } else if (action == 'del' && wb.sheets.length > 1) {
      setState(() {
        wb.sheets.removeAt(index);
        wb.structureDirty = true;
        _sheetIndex = _sheetIndex.clamp(0, wb.sheets.length - 1);
        _dirty = true;
        _invalidateCache();
      });
      _syncFormulaBar();
    }
  }

  Future<void> _saveWorkbook() async {
    final wb = _workbook;
    if (wb == null || _saving) return;
    final strings = ref.read(stringsProvider);
    final complexMsg = wb.complexFeatures.isNotEmpty
        ? strings.officeComplexSaveWarning(wb.complexFeatures.join(', '))
        : null;

    final mode = widget.isNewUnsaved
        ? SaveTargetMode.saveDuplicate
        : await showSaveOriginalOrDuplicateDialog(
            context,
            strings: strings,
            complexWarning: complexMsg,
          );
    if (mode == SaveTargetMode.cancel || !mounted) return;

    setState(() => _saving = true);
    try {
      final bytes = wb.saveToBytes(activeSheetIndex: _sheetIndex);
      final res = await saveEditedMediaBytes(
        context,
        strings: strings,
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

  Future<void> _exportPdf() async {
    final wb = _workbook;
    if (wb == null) return;
    final strings = ref.read(stringsProvider);
    final evalRows = <List<String>>[];
    for (int r = 0; r < _sheet.rows.length; r++) {
      evalRows.add(
        List<String>.generate(_colCount, (c) => _displayCell(r, c)),
      );
    }
    final ok = await StudioPdfExport.exportSpreadsheet(
      title: widget.item.name,
      sheetName: _sheet.name,
      rows: evalRows,
    );
    if (!mounted) return;
    showTopForegroundNotice(
      context,
      message: ok ? 'PDF exported to Download/Ibadia/AnyFile' : strings.anyFileSaveFailed,
      textDirection: strings.textDirection,
      icon: ok ? Icons.picture_as_pdf_rounded : Icons.error_outline_rounded,
    );
  }

  Future<void> _toggleStar() async {
    final updated = await confirmUnstarAndToggle(
      context,
      strings: ref.read(stringsProvider),
      itemKey: widget.item.stableKey,
      currentlyStarred: _meta.isStarred,
    );
    if (updated != null && mounted) {
      setState(() => _meta = updated);
    }
  }

  Future<void> _shareFile() async {
    await shareMediaItem(widget.item);
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final bg = isDark ? const Color(0xFF0F1419) : const Color(0xFFF8FAFC);

    return Directionality(
      textDirection: strings.textDirection,
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: isDark ? const Color(0xFF13221C) : _accent,
          foregroundColor: Colors.white,
          titleSpacing: 0,
          title: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      widget.readOnly
                          ? 'View only · AnyFile'
                          : (_dirty ? 'Unsaved changes' : 'Excel Studio'),
                      style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.82)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            if (!widget.readOnly)
              IconButton(
                tooltip: 'Layers',
                icon: Icon(
                  _layerPrefs.sheetLocked ? Icons.lock_rounded : Icons.layers_rounded,
                  size: 20,
                  color: _layerPrefs.sheetLocked ? const Color(0xFFFCD34D) : Colors.white,
                ),
                onPressed: _workbook == null ? null : _openLayersSheet,
              ),
            IconButton(
              tooltip: _meta.isStarred ? strings.mediaUnstarLabel : strings.mediaStarLabel,
              icon: Icon(_meta.isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                  color: _meta.isStarred ? const Color(0xFFFBBF24) : Colors.white),
              onPressed: _toggleStar,
            ),
            IconButton(
              tooltip: 'Export PDF',
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 21),
              onPressed: _workbook == null ? null : _exportPdf,
            ),
            IconButton(
              tooltip: 'Share',
              icon: const Icon(Icons.share_rounded, size: 20),
              onPressed: _shareFile,
            ),
            if (widget.readOnly)
              TextButton.icon(
                onPressed: () => launchFullAnyFileStudio(
                  context,
                  textDirection: strings.textDirection,
                  featureLabel: 'Excel Editor',
                ),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.edit_rounded, size: 17),
                label: const Text('Edit'),
              )
            else
              IconButton(
                tooltip: strings.anyFileSaveTitle,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.save_rounded),
                onPressed: _workbook == null || _saving ? null : _saveWorkbook,
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: _accent))
            : _legacyFallback
                ? _buildLegacyFallback(strings, cs)
                : Column(
                    children: [
                      if (_workbook!.complexFeatures.isNotEmpty)
                        _buildComplexBanner(strings, isDark),
                      if (!widget.readOnly && _showRibbon)
                        _buildRibbon(strings, isDark, cs),
                      if (!widget.readOnly) _buildFormulaBar(isDark, cs),
                      if (!widget.readOnly && _selMode != _ExcelSelMode.cell)
                        _buildSelectionActionStrip(isDark, cs),
                      if (_showFilterBar) _buildFilterBar(isDark, cs),
                      Expanded(
                        child: PinchZoomViewport(
                          minScale: 0.2,
                          maxScale: 8.0,
                          panEnabled: !_isDraggingRangeGrip,
                          accentColor: _accent,
                          child: _buildGrid(isDark, cs),
                        ),
                      ),
                      _buildStatusBar(isDark, cs),
                      _buildSheetTabs(isDark, cs),
                    ],
                  ),
      ),
    );
  }

  Widget _buildSelectionActionStrip(bool isDark, ColorScheme cs) {
    final isRow = _selMode == _ExcelSelMode.row;
    final isCol = _selMode == _ExcelSelMode.column;
    final (r1, c1, r2, c2) = _selectedBounds();
    final ref = isRow
        ? 'Row ${r1 + 1}${r2 > r1 ? ':${r2 + 1}' : ''}'
        : (isCol
            ? 'Col ${SpreadsheetFormulaEngine.colLabel(c1)}${c2 > c1 ? ':${SpreadsheetFormulaEngine.colLabel(c2)}' : ''}'
            : '${SpreadsheetFormulaEngine.colLabel(c1)}${r1 + 1}:${SpreadsheetFormulaEngine.colLabel(c2)}${r2 + 1}');

    Widget chip(IconData icon, String label, VoidCallback onTap, {Color? color}) {
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ActionChip(
          visualDensity: VisualDensity.compact,
          avatar: Icon(icon, size: 15, color: color ?? _accent),
          label: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: color ?? cs.onSurface,
            ),
          ),
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
          onPressed: onTap,
        ),
      );
    }

    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF132620) : const Color(0xFFECFDF5),
        border: Border(bottom: BorderSide(color: _accent.withValues(alpha: 0.35))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                ref,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: _accent,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          chip(Icons.content_copy_rounded, 'Copy', _copySelection),
          chip(Icons.content_cut_rounded, 'Cut', _cutSelection),
          chip(Icons.content_paste_rounded, 'Paste', _pasteClipboard),
          chip(Icons.backspace_outlined, 'Clear Values', _clearSelectedValues),
          chip(Icons.format_clear_rounded, 'Clear Format', _clearSelectedFormat),
          if (r2 > r1) chip(Icons.south_rounded, 'Fill Down', _autoFillDown),
          if (c2 > c1) chip(Icons.east_rounded, 'Fill Right', _autoFillRight),
          chip(Icons.merge_rounded, 'Merge', _mergeOrUnmergeDialog),
          if (isRow) ...[
            chip(Icons.visibility_off_outlined, 'Hide Row', _hideSelectedRows),
            chip(Icons.add_rounded, 'Insert', _addRow),
            chip(Icons.delete_outline_rounded, 'Delete', _deleteRow, color: const Color(0xFFDC2626)),
          ],
          if (isCol) ...[
            chip(Icons.visibility_off_outlined, 'Hide Col', _hideSelectedCols),
            chip(Icons.sort_by_alpha_rounded, 'Sort A→Z', () => _sortByColumn(ascending: true)),
            chip(Icons.filter_alt_outlined, 'Filter', () => setState(() {
                  _filterCol = _selCol;
                  _showFilterBar = true;
                })),
            chip(Icons.add_rounded, 'Insert', _addCol),
            chip(Icons.delete_outline_rounded, 'Delete', _deleteCol, color: const Color(0xFFDC2626)),
          ],
          chip(Icons.close_rounded, 'Done', () => setState(() {
                _selMode = _ExcelSelMode.cell;
                _anchorRow = null;
                _anchorCol = null;
              })),
        ],
      ),
    );
  }

  Widget _buildLegacyFallback(AppStrings strings, ColorScheme cs) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.table_chart_rounded, size: 56, color: _accent),
            const SizedBox(height: 14),
            Text(widget.item.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(strings.anyFileLegacyBinaryNote, textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
            const SizedBox(height: 18),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: _accent),
              onPressed: () => MediaLibraryBridge.instance.openExternalApp(
                filePath: widget.item.path,
                contentUri: widget.item.contentUri,
                mimeType: widget.item.mimeType,
              ),
              icon: const Icon(Icons.open_in_new_rounded),
              label: Text(strings.anyFileOpenExternal),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComplexBanner(AppStrings strings, bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.22 : 0.12),
      child: Row(
        children: [
          const Icon(Icons.shield_outlined, size: 16, color: Color(0xFFD97706)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${strings.officeComplexPreservedPrefix}: ${_workbook!.complexFeatures.join(', ')}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRibbon(AppStrings strings, bool isDark, ColorScheme cs) {
    final activeStyle = _workbook!.styleFor(_sheet, _selRow, _selCol);
    final surface = isDark ? const Color(0xFF172026) : Colors.white;
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: [
          _ribBtn(Icons.undo_rounded, 'Undo', _undoStack.isNotEmpty ? _undo : null),
          _ribBtn(Icons.redo_rounded, 'Redo', _redoStack.isNotEmpty ? _redo : null),
          _ribDivider(cs),
          _ribBtn(Icons.format_bold_rounded, 'Bold',
              () => _applyStyleToSelection((s) => s.copyWith(bold: !s.bold)),
              active: activeStyle.bold),
          _ribBtn(Icons.format_italic_rounded, 'Italic',
              () => _applyStyleToSelection((s) => s.copyWith(italic: !s.italic)),
              active: activeStyle.italic),
          _ribBtn(Icons.format_underlined_rounded, 'Underline',
              () => _applyStyleToSelection((s) => s.copyWith(underline: !s.underline)),
              active: activeStyle.underline),
          _ribBtn(Icons.strikethrough_s_rounded, 'Strike',
              () => _applyStyleToSelection((s) => s.copyWith(strike: !s.strike)),
              active: activeStyle.strike),
          _ribBtn(Icons.text_decrease_rounded, 'Smaller',
              () => _applyStyleToSelection((s) => s.copyWith(fontSize: (s.fontSize - 1).clamp(7, 36)))),
          _ribBtn(Icons.text_increase_rounded, 'Larger',
              () => _applyStyleToSelection((s) => s.copyWith(fontSize: (s.fontSize + 1).clamp(7, 36)))),
          _ribDivider(cs),
          _ribBtn(Icons.format_color_fill_rounded, 'Fill Color',
              () => _pickColor(title: 'Cell Fill Color', isBg: true)),
          _ribBtn(Icons.format_color_text_rounded, 'Text Color',
              () => _pickColor(title: 'Text Color', isBg: false)),
          _ribBtn(Icons.border_all_rounded, strings.officeBordersLabel, _pickBorders),
          _ribDivider(cs),
          _ribBtn(Icons.format_align_left_rounded, 'Left',
              () => _applyStyleToSelection((s) => s.copyWith(hAlign: 'left')),
              active: activeStyle.hAlign == 'left'),
          _ribBtn(Icons.format_align_center_rounded, 'Center',
              () => _applyStyleToSelection((s) => s.copyWith(hAlign: 'center')),
              active: activeStyle.hAlign == 'center'),
          _ribBtn(Icons.format_align_right_rounded, 'Right',
              () => _applyStyleToSelection((s) => s.copyWith(hAlign: 'right')),
              active: activeStyle.hAlign == 'right'),
          _ribBtn(Icons.wrap_text_rounded, strings.officeWrapLabel,
              () => _applyStyleToSelection((s) => s.copyWith(wrapText: !s.wrapText)),
              active: activeStyle.wrapText),
          _ribDivider(cs),
          _ribBtn(Icons.merge_rounded, strings.officeMergeLabel, _mergeOrUnmergeDialog,
              active: _findMerge(_selRow, _selCol) != null),
          _ribBtn(Icons.tag_rounded, strings.officeNumFmtLabel, _pickNumFmt),
          _ribBtn(Icons.push_pin_outlined, strings.officeFreezeLabel, _pickFreezeMode,
              active: _sheet.freezeRows > 0 || _sheet.freezeCols > 0),
          _ribBtn(Icons.filter_alt_outlined, strings.officeFilterLabel,
              () => setState(() {
                _filterCol = _selCol;
                _showFilterBar = !_showFilterBar;
              }),
              active: _showFilterBar),
          _ribDivider(cs),
          _ribBtn(Icons.add_box_outlined, 'Add Row', _addRow),
          _ribBtn(Icons.indeterminate_check_box_outlined, 'Del Row', _deleteRow),
          _ribBtn(Icons.view_column_rounded, strings.officeInsertColLabel, _addCol),
          _ribBtn(Icons.delete_sweep_outlined, strings.officeDeleteColLabel, _deleteCol),
          _ribDivider(cs),
          _ribBtn(Icons.bar_chart_rounded, 'Chart', _showQuickChart),
          _ribBtn(Icons.find_replace_rounded, strings.proFindReplace, _showFindReplace),
        ],
      ),
    );
  }

  Widget _ribBtn(IconData icon, String tip, VoidCallback? onTap, {bool active = false}) {
    return Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          width: 40,
          height: 36,
          margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 1.5),
          decoration: BoxDecoration(
            color: active ? _accent.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 19,
            color: onTap == null
                ? Colors.grey.withValues(alpha: 0.4)
                : (active ? _accent : Theme.of(context).colorScheme.onSurface),
          ),
        ),
      ),
    );
  }

  Widget _ribDivider(ColorScheme cs) => Container(
        width: 1,
        height: 22,
        margin: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        color: cs.outlineVariant.withValues(alpha: 0.5),
      );

  Widget _buildFormulaBar(bool isDark, ColorScheme cs) {
    final coord = '${SpreadsheetFormulaEngine.colLabel(_selCol)}${_selRow + 1}';
    final isFormula = _fxCtrl.text.startsWith('=');
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131B20) : Colors.white,
        border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => setState(() => _showRibbon = !_showRibbon),
                  child: Container(
                    width: 48,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      coord,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _accent,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'fx',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    fontStyle: FontStyle.italic,
                    color: isFormula ? _accent : cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _fxCtrl,
                    focusNode: _fxFocus,
                    style: const TextStyle(
                      fontSize: 13,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'Value or =SUM(A1:A5)',
                    ),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _commitFormulaBar(moveDown: true),
                  ),
                ),
                IconButton(
                  tooltip: 'Apply',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.check_rounded, size: 20, color: _accent),
                  onPressed: () => _commitFormulaBar(moveDown: false),
                ),
              ],
            ),
          ),
          if (_fxFocus.hasFocus || isFormula)
            SizedBox(
              height: 30,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: 10, right: 10, bottom: 4),
                itemCount: _formulaChips.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) => ActionChip(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                  label: Text(_formulaChips[i], style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  onPressed: () {
                    final cur = _fxCtrl.text;
                    final next = cur.startsWith('=') && !cur.endsWith('(')
                        ? '$cur${_formulaChips[i].substring(1)}'
                        : _formulaChips[i];
                    setState(() {
                      _fxCtrl.text = next;
                      _fxCtrl.selection = TextSelection.collapsed(offset: next.length);
                    });
                    _fxFocus.requestFocus();
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(bool isDark, ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      color: isDark ? const Color(0xFF172229) : const Color(0xFFECFDF5),
      child: Row(
        children: [
          Text(
            'Filter ${SpreadsheetFormulaEngine.colLabel(_filterCol)}:',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _accent),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _filterCtrl,
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Type text to filter rows...',
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              ),
              onChanged: (v) => setState(() => _filterQuery = v),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () {
              _filterCtrl.clear();
              setState(() {
                _filterQuery = '';
                _showFilterBar = false;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildGrid(bool isDark, ColorScheme cs) {
    final visibleCols = _visibleColIndices();
    final visibleRows = _visibleRowIndices();
    final int fRows = _sheet.freezeRows.clamp(0, math.min(3, visibleRows.length)).toInt();
    final int fCols = _sheet.freezeCols.clamp(0, math.min(2, visibleCols.length)).toInt();

    final gridLineColor = isDark ? const Color(0xFF28343B) : const Color(0xFFE2E8F0);
    final headerBg = isDark ? const Color(0xFF1B242A) : const Color(0xFFF1F5F9);
    final headerText = isDark ? Colors.white70 : const Color(0xFF334155);

    double totalBodyW = 0;
    for (int ci = fCols; ci < visibleCols.length; ci++) {
      totalBodyW += _colWidth(visibleCols[ci]);
    }
    double totalFrozenColW = 0;
    for (int ci = 0; ci < fCols; ci++) {
      totalFrozenColW += _colWidth(visibleCols[ci]);
    }
    double totalFrozenRowH = 0;
    for (int i = 0; i < fRows; i++) {
      totalFrozenRowH += _rowHeight(visibleRows[i]);
    }
    double totalBodyH = 0;
    for (int i = fRows; i < visibleRows.length; i++) {
      totalBodyH += _rowHeight(visibleRows[i]);
    }

    final (selR1, selC1, selR2, selC2) = _selectedBounds();

    void handleGripDragUpdate(DragUpdateDetails d) {
      _gripAccumDx += d.delta.dx;
      _gripAccumDy += d.delta.dy;

      // Map cumulative drag offset from grip origin cell into target row/col index.
      int targetRow = _gripOriginRow;
      double accY = _gripAccumDy;
      if (accY > 0) {
        int r = _gripOriginRow;
        while (r + 1 < _sheet.rows.length) {
          final h = _rowHeight(r);
          if (accY > h * 0.55) {
            accY -= h;
            r++;
          } else {
            break;
          }
        }
        targetRow = r;
      } else if (accY < 0) {
        int r = _gripOriginRow;
        while (r - 1 >= 0) {
          final h = _rowHeight(r - 1);
          if (-accY > h * 0.55) {
            accY += h;
            r--;
          } else {
            break;
          }
        }
        targetRow = r;
      }

      int targetCol = _gripOriginCol;
      double accX = _gripAccumDx;
      if (accX > 0) {
        int c = _gripOriginCol;
        while (c + 1 < _colCount) {
          final w = _colWidth(c);
          if (accX > w * 0.55) {
            accX -= w;
            c++;
          } else {
            break;
          }
        }
        targetCol = c;
      } else if (accX < 0) {
        int c = _gripOriginCol;
        while (c - 1 >= 0) {
          final w = _colWidth(c - 1);
          if (-accX > w * 0.55) {
            accX += w;
            c--;
          } else {
            break;
          }
        }
        targetCol = c;
      }

      if (targetRow != _selRow || targetCol != _selCol || _selMode != _ExcelSelMode.range) {
        setState(() {
          _anchorRow ??= _gripOriginRow;
          _anchorCol ??= _gripOriginCol;
          _selRow = targetRow;
          _selCol = targetCol;
          _selMode = _ExcelSelMode.range;
        });
      }
    }

    Widget buildColHeaderCell(int c) {
      final isSel = (_selMode == _ExcelSelMode.column && c >= selC1 && c <= selC2) ||
          (_selMode != _ExcelSelMode.column && c == _selCol);
      return GestureDetector(
        onTap: () => _selectEntireCol(c),
        onLongPress: () => _showColumnMenu(c),
        child: Container(
          width: _colWidth(c),
          height: _colHeaderH,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _selMode == _ExcelSelMode.column && c >= selC1 && c <= selC2
                ? _accent
                : (isSel ? _accent.withValues(alpha: 0.16) : headerBg),
            border: Border(
              right: BorderSide(color: gridLineColor, width: 0.8),
              bottom: BorderSide(color: gridLineColor, width: 1),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  SpreadsheetFormulaEngine.colLabel(c),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                    color: _selMode == _ExcelSelMode.column && c >= selC1 && c <= selC2
                        ? Colors.white
                        : (isSel ? _accent : headerText),
                  ),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (d) {
                  setState(() {
                    _sheet.colWidths[c] = (_colWidth(c) + d.delta.dx).clamp(48.0, 420.0);
                    _sheet.dimsDirty = true;
                    _dirty = true;
                  });
                },
                child: const SizedBox(width: 10, height: _colHeaderH),
              ),
            ],
          ),
        ),
      );
    }

    Widget buildRowHeaderCell(int r) {
      final isFullRow = _selMode == _ExcelSelMode.row && r >= selR1 && r <= selR2;
      final isSel = isFullRow || (_selMode != _ExcelSelMode.row && r == _selRow);
      return GestureDetector(
        onTap: () => _selectEntireRow(r),
        child: Container(
          width: _rowHeaderW,
          height: _rowHeight(r),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isFullRow
                ? _accent
                : (isSel ? _accent.withValues(alpha: 0.16) : headerBg),
            border: Border(
              right: BorderSide(color: gridLineColor, width: 1),
              bottom: BorderSide(color: gridLineColor, width: 0.8),
            ),
          ),
          child: Text(
            '${r + 1}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
              color: isFullRow ? Colors.white : (isSel ? _accent : headerText),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
    }

    Widget buildCell(int r, int c) {
      final merge = _findMerge(r, c);
      if (merge != null && !merge.isAnchor(r, c)) {
        return const SizedBox.shrink();
      }
      double w = _colWidth(c);
      double h = _rowHeight(r);
      if (merge != null) {
        w = 0;
        for (int mc = merge.startCol; mc <= merge.endCol; mc++) {
          w += _colWidth(mc);
        }
        h = 0;
        for (int mr = merge.startRow; mr <= merge.endRow; mr++) {
          h += _rowHeight(mr);
        }
      }

      final style = _workbook!.styleFor(_sheet, r, c);
      final isActive = r == _selRow && c == _selCol;
      final isBottomRightCorner = r == selR2 && c == selC2;
      final inRange = r >= selR1 && r <= selR2 && c >= selC1 && c <= selC2;
      final text = _displayCell(r, c);

      final Color cellBg = xlsxArgbToColor(style.bgColor) ??
          (isDark ? const Color(0xFF0F1419) : Colors.white);
      final Color cellFg = xlsxArgbToColor(style.textColor) ??
          (isDark ? Colors.white : const Color(0xFF111827));
      final Color bColor = xlsxArgbToColor(style.borderColor) ?? gridLineColor;

      final TextAlign tAlign;
      switch (style.hAlign) {
        case 'center':
          tAlign = TextAlign.center;
          break;
        case 'right':
          tAlign = TextAlign.right;
          break;
        case 'left':
          tAlign = TextAlign.left;
          break;
        default:
          final isNum = double.tryParse(text.replaceAll(',', '').replaceAll('%', '').trim()) != null;
          tAlign = isNum ? TextAlign.right : TextAlign.left;
      }

      final Alignment boxAlign;
      if (style.vAlign == 'top') {
        boxAlign = tAlign == TextAlign.center
            ? Alignment.topCenter
            : (tAlign == TextAlign.right ? Alignment.topRight : Alignment.topLeft);
      } else if (style.vAlign == 'bottom') {
        boxAlign = tAlign == TextAlign.center
            ? Alignment.bottomCenter
            : (tAlign == TextAlign.right ? Alignment.bottomRight : Alignment.bottomLeft);
      } else {
        boxAlign = tAlign == TextAlign.center
            ? Alignment.center
            : (tAlign == TextAlign.right ? Alignment.centerRight : Alignment.centerLeft);
      }

      final decoList = <TextDecoration>[];
      if (style.underline) decoList.add(TextDecoration.underline);
      if (style.strike) decoList.add(TextDecoration.lineThrough);

      final cellBody = GestureDetector(
        onTap: () => _selectCell(r, c),
        onDoubleTap: widget.readOnly
            ? null
            : () {
                _selectCell(r, c);
                if (_checkSheetUnlocked()) {
                  _fxFocus.requestFocus();
                }
              },
        onLongPress: () => _selectCell(r, c, extendRange: true),
        child: Container(
          width: w,
          height: h,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          alignment: boxAlign,
          decoration: BoxDecoration(
            color: inRange && !isActive
                ? Color.alphaBlend(_accent.withValues(alpha: 0.14), cellBg)
                : cellBg,
            border: Border(
              top: BorderSide(
                color: (isActive || (inRange && r == selR1))
                    ? _accent
                    : (style.borderTop ? bColor : Colors.transparent),
                width: (isActive || (inRange && r == selR1)) ? 2 : (style.borderTop ? 1.1 : 0),
              ),
              left: BorderSide(
                color: (isActive || (inRange && c == selC1))
                    ? _accent
                    : (style.borderLeft ? bColor : Colors.transparent),
                width: (isActive || (inRange && c == selC1)) ? 2 : (style.borderLeft ? 1.1 : 0),
              ),
              right: BorderSide(
                color: (isActive || (inRange && c == selC2))
                    ? _accent
                    : (style.borderRight ? bColor : gridLineColor),
                width: (isActive || (inRange && c == selC2)) ? 2 : (style.borderRight ? 1.1 : 0.7),
              ),
              bottom: BorderSide(
                color: (isActive || (inRange && r == selR2))
                    ? _accent
                    : (style.borderBottom ? bColor : gridLineColor),
                width: (isActive || (inRange && r == selR2)) ? 2 : (style.borderBottom ? 1.1 : 0.7),
              ),
            ),
          ),
          child: Text(
            text,
            textAlign: tAlign,
            maxLines: style.wrapText ? 4 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: style.fontSize.clamp(8.5, 22.0),
              fontWeight: style.bold ? FontWeight.w700 : FontWeight.w400,
              fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
              decoration: decoList.isEmpty ? TextDecoration.none : TextDecoration.combine(decoList),
              color: text.startsWith('#') ? Colors.redAccent : cellFg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );

      if (!isBottomRightCorner) return cellBody;

      return SizedBox(
        width: w,
        height: h,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            cellBody,
            Positioned(
              right: -13,
              bottom: -13,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) {
                  setState(() {
                    _isDraggingRangeGrip = true;
                    _gripAccumDx = 0.0;
                    _gripAccumDy = 0.0;
                    _gripOriginRow = selR2;
                    _gripOriginCol = selC2;
                    _anchorRow ??= selR1;
                    _anchorCol ??= selC1;
                  });
                },
                onPanUpdate: handleGripDragUpdate,
                onPanEnd: (_) => setState(() => _isDraggingRangeGrip = false),
                onPanCancel: () => setState(() => _isDraggingRangeGrip = false),
                child: const SizedBox(
                  width: 28,
                  height: 28,
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _accent,
                        shape: BoxShape.circle,
                        border: Border.fromBorderSide(
                          BorderSide(color: Colors.white, width: 2),
                        ),
                        boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 3)],
                      ),
                      child: SizedBox(width: 12, height: 12),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget buildCellStrip(int r, int startCi, int endCi) {
      double width = 0;
      for (int ci = startCi; ci < endCi; ci++) {
        width += _colWidth(visibleCols[ci]);
      }
      final children = <Widget>[];
      double left = 0;
      for (int ci = startCi; ci < endCi; ci++) {
        final c = visibleCols[ci];
        final m = _findMerge(r, c);
        if (m == null || m.isAnchor(r, c)) {
          children.add(Positioned(left: left, top: 0, child: buildCell(r, c)));
        }
        left += _colWidth(c);
      }
      return SizedBox(
        width: width,
        height: _rowHeight(r),
        child: Stack(clipBehavior: Clip.none, children: children),
      );
    }

    return Column(
      children: [
        // Top header row (corner + frozen col headers + scrollable col headers)
        SizedBox(
          height: _colHeaderH,
          child: Row(
            children: [
              GestureDetector(
                onTap: () => setState(() {
                  _anchorRow = 0;
                  _anchorCol = 0;
                  _selRow = math.max(0, _sheet.rows.length - 1);
                  _selCol = math.max(0, _colCount - 1);
                  _selMode = _ExcelSelMode.range;
                }),
                child: Container(
                  width: _rowHeaderW,
                  height: _colHeaderH,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: headerBg,
                    border: Border(
                      right: BorderSide(color: gridLineColor, width: 1),
                      bottom: BorderSide(color: gridLineColor, width: 1),
                    ),
                  ),
                  child: const Icon(Icons.select_all_rounded, size: 15, color: _accent),
                ),
              ),
              for (int ci = 0; ci < fCols; ci++) buildColHeaderCell(visibleCols[ci]),
              Expanded(
                child: SingleChildScrollView(
                  controller: _colHeaderHScroll,
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int ci = fCols; ci < visibleCols.length; ci++)
                        buildColHeaderCell(visibleCols[ci]),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        // Frozen top rows (if any)
        if (fRows > 0)
          SizedBox(
            height: totalFrozenRowH,
            child: Row(
              children: [
                Column(children: [for (int i = 0; i < fRows; i++) buildRowHeaderCell(visibleRows[i])]),
                if (fCols > 0)
                  Column(
                    children: [
                      for (int i = 0; i < fRows; i++) buildCellStrip(visibleRows[i], 0, fCols),
                    ],
                  ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const ClampingScrollPhysics(),
                    child: Column(
                      children: [
                        for (int i = 0; i < fRows; i++)
                          buildCellStrip(visibleRows[i], fCols, visibleCols.length),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        // Main scrollable grid body
        Expanded(
          child: Row(
            children: [
              // Row headers
              SizedBox(
                width: _rowHeaderW + totalFrozenColW,
                child: SingleChildScrollView(
                  controller: _rowHeaderVScroll,
                  child: Column(
                    children: [
                      for (int i = fRows; i < visibleRows.length; i++)
                        Row(
                          children: [
                            buildRowHeaderCell(visibleRows[i]),
                            if (fCols > 0) buildCellStrip(visibleRows[i], 0, fCols),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              // Scrollable cells
              Expanded(
                child: SingleChildScrollView(
                  controller: _bodyHScroll,
                  scrollDirection: Axis.horizontal,
                  physics: _isDraggingRangeGrip
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  child: SizedBox(
                    width: totalBodyW,
                    child: SingleChildScrollView(
                      controller: _bodyVScroll,
                      physics: _isDraggingRangeGrip
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      child: SizedBox(
                        height: totalBodyH,
                        child: Column(
                          children: [
                            for (int i = fRows; i < visibleRows.length; i++)
                              buildCellStrip(visibleRows[i], fCols, visibleCols.length),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatusBar(bool isDark, ColorScheme cs) {
    final stats = _selectionStats();
    final (r1, c1, r2, c2) = _selectedBounds();
    final isRange = r2 > r1 || c2 > c1;
    final rangeLabel = isRange
        ? '${SpreadsheetFormulaEngine.colLabel(c1)}${r1 + 1}:${SpreadsheetFormulaEngine.colLabel(c2)}${r2 + 1}'
        : '${SpreadsheetFormulaEngine.colLabel(_selCol)}${_selRow + 1}';

    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141D22) : const Color(0xFFF1F5F9),
        border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45))),
      ),
      child: Row(
        children: [
          Text(
            rangeLabel,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: _accent,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          if (stats.count > 0)
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: Text(
                  'Count: ${stats.count}  ·  Sum: ${_fmtStat(stats.sum)}  ·  Avg: ${_fmtStat(stats.avg)}  ·  Min: ${_fmtStat(stats.minVal)}  ·  Max: ${_fmtStat(stats.maxVal)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            )
          else
            const Spacer(),
        ],
      ),
    );
  }

  String _fmtStat(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);

  Widget _buildSheetTabs(bool isDark, ColorScheme cs) {
    final wb = _workbook!;
    return SafeArea(
      top: false,
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF10181D) : Colors.white,
          border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5))),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Add Sheet',
              icon: const Icon(Icons.add_rounded, color: _accent, size: 22),
              onPressed: _addSheet,
            ),
            Expanded(
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: wb.sheets.length,
                itemBuilder: (_, i) {
                  final s = wb.sheets[i];
                  final active = i == _sheetIndex;
                  final tabClr = xlsxArgbToColor(s.tabColor) ?? _accent;
                  return InkWell(
                    onTap: () {
                      setState(() {
                        _sheetIndex = i;
                        _selRow = 0;
                        _selCol = 0;
                        _anchorRow = null;
                        _anchorCol = null;
                        _invalidateCache();
                      });
                      _syncFormulaBar();
                    },
                    onLongPress: () => _sheetTabOptions(i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active ? tabClr.withValues(alpha: 0.12) : Colors.transparent,
                        border: Border(
                          top: BorderSide(color: active ? tabClr : Colors.transparent, width: 2.5),
                          right: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.35)),
                        ),
                      ),
                      child: Text(
                        s.name,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                          color: active ? tabClr : cs.onSurfaceVariant,
                        ),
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

class _SimpleBarChartPainter extends CustomPainter {
  final List<double> values;
  final Color color;

  const _SimpleBarChartPainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    double maxVal = values.fold<double>(0.0, (m, v) => v.abs() > m ? v.abs() : m);
    if (maxVal <= 0) maxVal = 1.0;

    const gap = 6.0;
    final barW = math.max(6.0, (size.width - gap * (values.length + 1)) / values.length);
    final paint = Paint()..color = color;
    final axis = Paint()
      ..color = Colors.grey.withValues(alpha: 0.45)
      ..strokeWidth = 1;

    canvas.drawLine(Offset(0, size.height - 2), Offset(size.width, size.height - 2), axis);
    double x = gap;
    for (final v in values) {
      final h = (v.abs() / maxVal) * (size.height - 14);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - 2 - h, barW, h),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, paint);
      x += barW + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _SimpleBarChartPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}
