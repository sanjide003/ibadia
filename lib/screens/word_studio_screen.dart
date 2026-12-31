import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/file_layer_prefs_service.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/ooxml_docx_engine.dart';
import '../services/studio_pdf_export.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/standalone_apps_sheet.dart';
import '../widgets/studio_canvas_controls.dart';
import '../widgets/web_pwa_widgets.dart';

class WordStudioScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;
  final Uint8List? initialBytes;
  final bool isNewUnsaved;
  final bool readOnly;

  const WordStudioScreen({
    super.key,
    required this.item,
    required this.initialMeta,
    this.initialBytes,
    this.isNewUnsaved = false,
    this.readOnly = false,
  });

  @override
  ConsumerState<WordStudioScreen> createState() => _WordStudioScreenState();
}

class _WordUndoSnapshot {
  final List<DocxBlock> blocks;
  final int activeIndex;
  const _WordUndoSnapshot({required this.blocks, required this.activeIndex});
}

class _WordStudioScreenState extends ConsumerState<WordStudioScreen> {
  static const Color _accent = Color(0xFF1D4ED8);

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scrollCtrl = ScrollController();

  late MediaItemMeta _meta;
  OoxmlDocxDocument? _doc;
  bool _loading = true;
  bool _saving = false;
  bool _legacyFallback = false;
  bool _dirty = false;
  bool _pageView = true;
  int _activeIndex = 0;
  FileLayerPrefs _layerPrefs = const FileLayerPrefs();

  final List<_WordUndoSnapshot> _undoStack = [];
  final List<_WordUndoSnapshot> _redoStack = [];
  final Map<int, TextEditingController> _controllers = {};

  static const List<Color> _textColors = [
    Color(0xFF111827),
    Color(0xFF374151),
    Color(0xFF1D4ED8),
    Color(0xFF047857),
    Color(0xFFB91C1C),
    Color(0xFFD97706),
    Color(0xFF6D28D9),
    Color(0xFF0E7490),
  ];

  static const List<Color> _highlightColors = [
    Color(0xFFFEF08A),
    Color(0xFFBBF7D0),
    Color(0xFFBFDBFE),
    Color(0xFFFECACA),
    Color(0xFFF5D0FE),
    Color(0xFFE5E7EB),
  ];

  @override
  void initState() {
    super.initState();
    _meta = widget.initialMeta;
    _dirty = widget.isNewUnsaved;
    _loadLayerPrefs();
    _loadDocument();
  }

  Future<void> _loadLayerPrefs() async {
    final loaded = await FileLayerPrefsService.instance.load(widget.item.stableKey);
    if (!mounted) return;
    setState(() => _layerPrefs = loaded);
  }

  String _blockLayerKey(DocxBlock block, int index) =>
      'word_${block.runtimeType}_$index';

  bool _isBlockHidden(DocxBlock block, int index) =>
      _layerPrefs.hiddenIds.contains(_blockLayerKey(block, index));

  bool _isBlockLocked(DocxBlock block, int index) =>
      _layerPrefs.lockedIds.contains(_blockLayerKey(block, index));

  void _showBlockLockedNotice() {
    showTopForegroundNotice(
      context,
      message: 'Block is locked. Unlock it in Layers.',
      textDirection: ref.read(stringsProvider).textDirection,
      icon: Icons.lock_rounded,
    );
  }

  Future<void> _openLayersSheet() async {
    final d = _doc;
    if (d == null) return;
    final entries = <StudioLayerEntry>[];
    for (int i = 0; i < d.blocks.length; i++) {
      final b = d.blocks[i];
      final key = _blockLayerKey(b, i);
      final String title;
      final String subtitle;
      final IconData icon;
      if (b is DocxParagraphBlock) {
        final clean = b.plainText.trim().replaceAll('\n', ' ');
        final isHeading = b.headingLevel >= 0;
        title = clean.isEmpty ? (isHeading ? 'Heading' : 'Paragraph ${i + 1}') : clean;
        subtitle = isHeading ? 'Heading ${b.headingLevel + 1}' : 'Paragraph';
        icon = isHeading ? Icons.title_rounded : Icons.notes_rounded;
      } else if (b is DocxTableBlock) {
        title = 'Table ${i + 1}';
        subtitle = '${b.rows.length} × ${b.colCount}';
        icon = Icons.table_chart_outlined;
      } else if (b is DocxImageBlock) {
        title = 'Image ${i + 1}';
        subtitle = '${b.widthPt.round()} pt';
        icon = Icons.image_outlined;
      } else if (b is DocxPageBreakBlock) {
        title = 'Page Break';
        subtitle = 'Block ${i + 1}';
        icon = Icons.insert_page_break_outlined;
      } else if (b is DocxUnknownBlock) {
        title = b.label;
        subtitle = 'Preserved XML';
        icon = Icons.shield_outlined;
      } else {
        title = 'Block ${i + 1}';
        subtitle = '';
        icon = Icons.layers_outlined;
      }
      entries.add(
        StudioLayerEntry(
          id: '$i',
          title: title,
          subtitle: subtitle,
          icon: icon,
          isHidden: _layerPrefs.hiddenIds.contains(key),
          isLocked: _layerPrefs.lockedIds.contains(key),
          isSelected: i == _activeIndex,
          canReorder: true,
          canDelete: d.blocks.length > 1,
        ),
      );
    }

    await showUnifiedLayersSheet(
      context,
      title: 'Document Layers',
      accent: _accent,
      entries: entries,
      emptyMessage: 'No document blocks yet.',
      onSelect: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= d.blocks.length) return;
        setState(() => _activeIndex = idx);
      },
      onToggleHide: (id) async {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= d.blocks.length) return;
        final updated = await FileLayerPrefsService.instance
            .toggleHide(widget.item.stableKey, _blockLayerKey(d.blocks[idx], idx));
        if (!mounted) return;
        setState(() => _layerPrefs = updated);
      },
      onToggleLock: (id) async {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= d.blocks.length) return;
        final updated = await FileLayerPrefsService.instance
            .toggleLock(widget.item.stableKey, _blockLayerKey(d.blocks[idx], idx));
        if (!mounted) return;
        setState(() => _layerPrefs = updated);
      },
      onMoveUp: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx <= 0 || idx >= d.blocks.length) return;
        setState(() => _activeIndex = idx);
        _moveActiveBlock(-1);
      },
      onMoveDown: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= d.blocks.length - 1) return;
        setState(() => _activeIndex = idx);
        _moveActiveBlock(1);
      },
      onDelete: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= d.blocks.length) return;
        if (_isBlockLocked(d.blocks[idx], idx)) {
          _showBlockLockedNotice();
          return;
        }
        setState(() => _activeIndex = idx);
        _deleteActiveBlock();
      },
    );
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadDocument() async {
    final ext = widget.item.effectiveExtension.toLowerCase();
    if (ext == 'doc') {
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
      final OoxmlDocxDocument loaded;
      if (bytes == null || bytes.isEmpty) {
        loaded = OoxmlDocxDocument.blank();
      } else if (ext == 'docx') {
        loaded = OoxmlDocxDocument.parseDocx(bytes);
      } else {
        loaded = OoxmlDocxDocument.parsePlainText(bytes);
      }
      if (!mounted) return;
      setState(() {
        _doc = loaded;
        _activeIndex = 0;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _doc = OoxmlDocxDocument.blank();
        _loading = false;
      });
    }
  }

  TextEditingController _ctrlFor(int index, String text) {
    final existing = _controllers[index];
    if (existing != null) {
      if (existing.text != text) {
        existing.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
      return existing;
    }
    final created = TextEditingController(text: text);
    _controllers[index] = created;
    return created;
  }

  void _rebuildControllers() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
  }

  void _pushUndo() {
    final d = _doc;
    if (d == null) return;
    _undoStack.add(_WordUndoSnapshot(blocks: d.snapshotBlocks(), activeIndex: _activeIndex));
    if (_undoStack.length > 30) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _undo() {
    if (_undoStack.isEmpty || _doc == null) return;
    _redoStack.add(_WordUndoSnapshot(blocks: _doc!.snapshotBlocks(), activeIndex: _activeIndex));
    final prev = _undoStack.removeLast();
    _rebuildControllers();
    setState(() {
      _doc!.blocks = prev.blocks;
      _doc!.bodyOrderDirty = true;
      _activeIndex = prev.activeIndex.clamp(0, _doc!.blocks.length - 1);
      _dirty = true;
    });
  }

  void _redo() {
    if (_redoStack.isEmpty || _doc == null) return;
    _undoStack.add(_WordUndoSnapshot(blocks: _doc!.snapshotBlocks(), activeIndex: _activeIndex));
    final next = _redoStack.removeLast();
    _rebuildControllers();
    setState(() {
      _doc!.blocks = next.blocks;
      _doc!.bodyOrderDirty = true;
      _activeIndex = next.activeIndex.clamp(0, _doc!.blocks.length - 1);
      _dirty = true;
    });
  }

  DocxParagraphBlock? get _activeParagraph {
    final d = _doc;
    if (d == null || _activeIndex < 0 || _activeIndex >= d.blocks.length) return null;
    final b = d.blocks[_activeIndex];
    return b is DocxParagraphBlock ? b : null;
  }

  void _mutateActiveParagraph(void Function(DocxParagraphBlock p) fn) {
    final p = _activeParagraph;
    if (p == null) return;
    _pushUndo();
    setState(() {
      fn(p);
      p.isDirty = true;
      _dirty = true;
    });
  }

  void _insertBlockAfterActive(DocxBlock block) {
    final d = _doc;
    if (d == null) return;
    _pushUndo();
    _rebuildControllers();
    setState(() {
      final at = (_activeIndex + 1).clamp(0, d.blocks.length);
      d.blocks.insert(at, block);
      d.bodyOrderDirty = true;
      _activeIndex = at;
      _dirty = true;
    });
  }

  void _deleteActiveBlock() {
    final d = _doc;
    if (d == null || d.blocks.length <= 1) return;
    final idx = _activeIndex.clamp(0, d.blocks.length - 1);
    if (_isBlockLocked(d.blocks[idx], idx)) {
      _showBlockLockedNotice();
      return;
    }
    _pushUndo();
    _rebuildControllers();
    setState(() {
      d.blocks.removeAt(idx);
      d.bodyOrderDirty = true;
      _activeIndex = _activeIndex.clamp(0, d.blocks.length - 1);
      _dirty = true;
    });
  }

  void _moveActiveBlock(int delta) {
    final d = _doc;
    if (d == null) return;
    final target = _activeIndex + delta;
    if (target < 0 || target >= d.blocks.length) return;
    _pushUndo();
    _rebuildControllers();
    setState(() {
      final blk = d.blocks.removeAt(_activeIndex);
      d.blocks.insert(target, blk);
      d.bodyOrderDirty = true;
      _activeIndex = target;
      _dirty = true;
    });
  }

  Future<void> _insertTableDialog() async {
    int rows = 3;
    int cols = 3;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(ref.read(stringsProvider).officeInsertTableLabel),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text('Rows'),
                  const Spacer(),
                  IconButton(onPressed: () => setLocal(() => rows = (rows - 1).clamp(1, 12)), icon: const Icon(Icons.remove)),
                  Text('$rows', style: const TextStyle(fontWeight: FontWeight.w700)),
                  IconButton(onPressed: () => setLocal(() => rows = (rows + 1).clamp(1, 12)), icon: const Icon(Icons.add)),
                ],
              ),
              Row(
                children: [
                  const Text('Columns'),
                  const Spacer(),
                  IconButton(onPressed: () => setLocal(() => cols = (cols - 1).clamp(1, 8)), icon: const Icon(Icons.remove)),
                  Text('$cols', style: const TextStyle(fontWeight: FontWeight.w700)),
                  IconButton(onPressed: () => setLocal(() => cols = (cols + 1).clamp(1, 8)), icon: const Icon(Icons.add)),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _accent),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Insert'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final table = DocxTableBlock(
      rows: List.generate(
        rows,
        (r) => List.generate(
          cols,
          (c) => DocxTableCell(
            text: r == 0 ? 'Column ${c + 1}' : '',
            bold: r == 0,
            shadingColor: r == 0 ? 0xFFEFF6FF : null,
          ),
        ),
      ),
      isDirty: true,
      isNew: true,
    );
    _insertBlockAfterActive(table);
  }

  Future<void> _insertImage() async {
    final d = _doc;
    if (d == null) return;
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final ext = picked.name.contains('.') ? picked.name.split('.').last : 'png';
      final imgBlock = d.addImage(bytes, ext: ext, widthPt: 300, heightPt: 190);
      _insertBlockAfterActive(imgBlock);
    } catch (_) {}
  }

  Future<void> _editTableCellDialog(DocxTableBlock tbl, int r, int c) async {
    final cell = tbl.rows[r][c];
    final ctrl = TextEditingController(text: cell.text);
    bool bold = cell.bold;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Cell R${r + 1} C${c + 1}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLines: 3,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Bold text'),
                value: bold,
                onChanged: (v) => setLocal(() => bold = v),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _accent),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      _pushUndo();
      setState(() {
        cell.text = ctrl.text;
        cell.bold = bold;
        tbl.isDirty = true;
        _dirty = true;
      });
    }
    ctrl.dispose();
  }

  Future<void> _pickStyle() async {
    const styles = [
      ('Normal', 'Normal', 11.0, false),
      ('Title', 'Title', 22.0, true),
      ('Heading 1', 'Heading1', 18.0, true),
      ('Heading 2', 'Heading2', 15.0, true),
      ('Heading 3', 'Heading3', 13.0, true),
      ('Quote', 'Quote', 11.5, false),
    ];
    final chosen = await showDialog<(String, String, double, bool)>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Paragraph Style'),
        children: [
          for (final s in styles)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, s),
              child: Text(
                s.$1,
                style: TextStyle(
                  fontSize: s.$3.clamp(12.0, 20.0),
                  fontWeight: s.$4 ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    _mutateActiveParagraph((p) {
      p.styleId = chosen.$2;
      for (final r in p.runs) {
        r.fontSize = chosen.$3;
        r.bold = chosen.$4;
        if (chosen.$2 == 'Quote') r.italic = true;
      }
    });
  }

  Future<void> _pickFontFamily() async {
    const fonts = ['PlusJakartaSans', 'Amiri', 'NotoSansMalayalam', 'NotoSansArabic', 'Georgia', 'Courier New'];
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Font Family'),
        children: [
          for (final f in fonts)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, f),
              child: Text(f),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    _mutateActiveParagraph((p) {
      for (final r in p.runs) {
        r.fontFamily = chosen;
      }
    });
  }

  Future<void> _pickColor({required bool isHighlight}) async {
    final colors = isHighlight ? _highlightColors : _textColors;
    final selected = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isHighlight ? 'Highlight Color' : 'Text Color'),
        content: Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in colors)
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => Navigator.pop(ctx, c.toARGB32()),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.grey.shade400),
                  ),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, -1), child: const Text('Clear')),
          TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Cancel')),
        ],
      ),
    );
    if (selected == null) return;
    _mutateActiveParagraph((p) {
      for (final r in p.runs) {
        if (isHighlight) {
          r.highlight = selected == -1 ? null : selected;
        } else {
          r.color = selected == -1 ? null : selected;
        }
      }
    });
  }

  Future<void> _pageSetupDialog() async {
    final d = _doc;
    if (d == null) return;
    bool landscape = d.pageSetup.landscape;
    String size = d.pageSetup.widthPt > 605 && !landscape ? 'Letter' : 'A4';
    double margin = d.pageSetup.marginLeftPt;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(ref.read(stringsProvider).officePageSetupLabel),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Paper Size', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(label: const Text('A4'), selected: size == 'A4', onSelected: (_) => setLocal(() => size = 'A4')),
                  ChoiceChip(label: const Text('Letter'), selected: size == 'Letter', onSelected: (_) => setLocal(() => size = 'Letter')),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Landscape'),
                value: landscape,
                onChanged: (v) => setLocal(() => landscape = v),
              ),
              const Text('Margins', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(label: const Text('Narrow'), selected: margin < 40, onSelected: (_) => setLocal(() => margin = 30)),
                  ChoiceChip(label: const Text('Normal'), selected: margin >= 40 && margin <= 62, onSelected: (_) => setLocal(() => margin = 54)),
                  ChoiceChip(label: const Text('Wide'), selected: margin > 62, onSelected: (_) => setLocal(() => margin = 72)),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _accent),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      setState(() {
        final baseW = size == 'Letter' ? 612.0 : 595.3;
        final baseH = size == 'Letter' ? 792.0 : 841.9;
        d.pageSetup.landscape = landscape;
        d.pageSetup.widthPt = landscape ? baseH : baseW;
        d.pageSetup.heightPt = landscape ? baseW : baseH;
        d.pageSetup.marginTopPt = margin;
        d.pageSetup.marginRightPt = margin;
        d.pageSetup.marginBottomPt = margin;
        d.pageSetup.marginLeftPt = margin;
        d.pageSetup.dirty = true;
        _dirty = true;
      });
    }
  }

  Future<void> _headerFooterDialog() async {
    final d = _doc;
    if (d == null) return;
    final hCtrl = TextEditingController(text: d.headerText);
    final fCtrl = TextEditingController(text: d.footerText);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ref.read(stringsProvider).officeHeaderFooterLabel),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: hCtrl, decoration: const InputDecoration(labelText: 'Header', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: fCtrl, decoration: const InputDecoration(labelText: 'Footer', border: OutlineInputBorder())),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _accent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        if (hCtrl.text != d.headerText) {
          d.headerText = hCtrl.text;
          d.headerDirty = true;
          _dirty = true;
        }
        if (fCtrl.text != d.footerText) {
          d.footerText = fCtrl.text;
          d.footerDirty = true;
          _dirty = true;
        }
      });
    }
    hCtrl.dispose();
    fCtrl.dispose();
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
            TextField(controller: findCtrl, autofocus: true, decoration: InputDecoration(labelText: strings.proFindHint, border: const OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: repCtrl, decoration: InputDecoration(labelText: strings.proReplaceHint, border: const OutlineInputBorder())),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(strings.closeLabel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _accent),
            onPressed: () {
              final q = findCtrl.text;
              final rep = repCtrl.text;
              if (q.isNotEmpty && _doc != null) {
                _pushUndo();
                int count = 0;
                for (final b in _doc!.blocks) {
                  if (b is DocxParagraphBlock) {
                    for (final r in b.runs) {
                      if (r.text.contains(q)) {
                        r.text = r.text.replaceAll(q, rep);
                        b.isDirty = true;
                        count++;
                      }
                    }
                  } else if (b is DocxTableBlock) {
                    for (final row in b.rows) {
                      for (final cell in row) {
                        if (cell.text.contains(q)) {
                          cell.text = cell.text.replaceAll(q, rep);
                          b.isDirty = true;
                          count++;
                        }
                      }
                    }
                  }
                }
                _rebuildControllers();
                if (count > 0) setState(() => _dirty = true);
                if (context.mounted) {
                  showTopForegroundNotice(
                    context,
                    message: 'Replaced $count match(es)',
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

  Future<void> _saveDocument() async {
    final d = _doc;
    if (d == null || _saving) return;
    final strings = ref.read(stringsProvider);
    final complexMsg = d.complexFeatures.isNotEmpty
        ? strings.officeComplexSaveWarning(d.complexFeatures.join(', '))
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
      final bytes = d.saveToBytes();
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
    final d = _doc;
    if (d == null) return;
    final strings = ref.read(stringsProvider);
    final ok = await StudioPdfExport.exportDocxDocument(
      title: widget.item.name,
      document: d,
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

    return Directionality(
      textDirection: strings.textDirection,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: isDark ? const Color(0xFF0E131B) : const Color(0xFFE8EEF5),
        drawer: _doc == null ? null : _buildOutlineDrawer(strings, isDark),
        appBar: AppBar(
          backgroundColor: isDark ? const Color(0xFF152036) : _accent,
          foregroundColor: Colors.white,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              Text(
                widget.readOnly
                    ? 'View only · AnyFile'
                    : (_dirty ? 'Unsaved changes' : 'Word Studio'),
                style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.82)),
              ),
            ],
          ),
          actions: [
            if (!widget.readOnly)
              IconButton(
                tooltip: 'Layers',
                icon: const Icon(Icons.layers_rounded, size: 20),
                onPressed: _doc == null ? null : _openLayersSheet,
              ),
            IconButton(
              tooltip: _pageView ? strings.officeReflowModeLabel : strings.officePageViewLabel,
              icon: Icon(_pageView ? Icons.view_headline_rounded : Icons.article_outlined, size: 20),
              onPressed: () => setState(() => _pageView = !_pageView),
            ),
            IconButton(
              tooltip: strings.officeOutlineLabel,
              icon: const Icon(Icons.format_list_bulleted_rounded, size: 20),
              onPressed: () => _scaffoldKey.currentState?.openDrawer(),
            ),
            IconButton(
              tooltip: _meta.isStarred ? strings.mediaUnstarLabel : strings.mediaStarLabel,
              icon: Icon(_meta.isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                  color: _meta.isStarred ? const Color(0xFFFBBF24) : Colors.white),
              onPressed: _toggleStar,
            ),
            IconButton(
              tooltip: 'Export PDF',
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 20),
              onPressed: _doc == null ? null : _exportPdf,
            ),
            IconButton(
              tooltip: 'Share',
              icon: const Icon(Icons.share_rounded, size: 19),
              onPressed: _shareFile,
            ),
            if (widget.readOnly)
              TextButton.icon(
                onPressed: () => launchFullAnyFileStudio(
                  context,
                  textDirection: strings.textDirection,
                  featureLabel: 'Word Editor',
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
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save_rounded),
                onPressed: _doc == null || _saving ? null : _saveDocument,
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: _accent))
            : _legacyFallback
                ? _buildLegacyFallback(strings, cs)
                : Column(
                    children: [
                      if (_doc!.complexFeatures.isNotEmpty) _buildComplexBanner(strings, isDark),
                      if (!widget.readOnly) _buildRibbon(strings, isDark, cs),
                      Expanded(child: _buildCanvas(isDark, cs)),
                      _buildStatusBar(isDark, cs),
                    ],
                  ),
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
            const Icon(Icons.description_rounded, size: 56, color: _accent),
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

  Widget _buildOutlineDrawer(AppStrings strings, bool isDark) {
    final headings = <(int index, DocxParagraphBlock p)>[];
    for (int i = 0; i < _doc!.blocks.length; i++) {
      final b = _doc!.blocks[i];
      if (b is DocxParagraphBlock && b.headingLevel >= 0 && b.plainText.trim().isNotEmpty) {
        headings.add((i, b));
      }
    }
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(strings.officeOutlineLabel, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _accent)),
            ),
            const Divider(height: 1),
            Expanded(
              child: headings.isEmpty
                  ? const Center(child: Padding(padding: EdgeInsets.all(20), child: Text('No headings found yet. Apply Title or Heading 1–3 style to paragraphs.')))
                  : ListView.builder(
                      itemCount: headings.length,
                      itemBuilder: (_, i) {
                        final h = headings[i];
                        return ListTile(
                          contentPadding: EdgeInsets.only(left: 16.0 + (h.$2.headingLevel * 12.0), right: 16),
                          title: Text(h.$2.plainText, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: h.$2.headingLevel <= 1 ? FontWeight.w700 : FontWeight.w500)),
                          onTap: () {
                            Navigator.pop(context);
                            setState(() => _activeIndex = h.$1);
                          },
                        );
                      },
                    ),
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
              '${strings.officeComplexPreservedPrefix}: ${_doc!.complexFeatures.join(', ')}',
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
    final p = _activeParagraph;
    final run = p?.primaryRun;
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161E2C) : Colors.white,
        border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: [
          _ribBtn(Icons.undo_rounded, 'Undo', _undoStack.isNotEmpty ? _undo : null),
          _ribBtn(Icons.redo_rounded, 'Redo', _redoStack.isNotEmpty ? _redo : null),
          _ribDivider(cs),
          _ribBtn(Icons.title_rounded, 'Paragraph Style', p != null ? _pickStyle : null),
          _ribBtn(Icons.font_download_outlined, 'Font Family', p != null ? _pickFontFamily : null),
          _ribBtn(Icons.format_bold_rounded, 'Bold', p != null ? () => _mutateActiveParagraph((b) {
                final next = !b.primaryRun.bold;
                for (final r in b.runs) {
                  r.bold = next;
                }
              }) : null, active: run?.bold ?? false),
          _ribBtn(Icons.format_italic_rounded, 'Italic', p != null ? () => _mutateActiveParagraph((b) {
                final next = !b.primaryRun.italic;
                for (final r in b.runs) {
                  r.italic = next;
                }
              }) : null, active: run?.italic ?? false),
          _ribBtn(Icons.format_underlined_rounded, 'Underline', p != null ? () => _mutateActiveParagraph((b) {
                final next = !b.primaryRun.underline;
                for (final r in b.runs) {
                  r.underline = next;
                }
              }) : null, active: run?.underline ?? false),
          _ribBtn(Icons.strikethrough_s_rounded, 'Strike', p != null ? () => _mutateActiveParagraph((b) {
                final next = !b.primaryRun.strike;
                for (final r in b.runs) {
                  r.strike = next;
                }
              }) : null, active: run?.strike ?? false),
          _ribBtn(Icons.text_decrease_rounded, 'Smaller', p != null ? () => _mutateActiveParagraph((b) {
                for (final r in b.runs) {
                  r.fontSize = ((r.fontSize ?? 11.5) - 1).clamp(8.0, 36.0);
                }
              }) : null),
          _ribBtn(Icons.text_increase_rounded, 'Larger', p != null ? () => _mutateActiveParagraph((b) {
                for (final r in b.runs) {
                  r.fontSize = ((r.fontSize ?? 11.5) + 1).clamp(8.0, 36.0);
                }
              }) : null),
          _ribBtn(Icons.format_color_text_rounded, 'Text Color', p != null ? () => _pickColor(isHighlight: false) : null),
          _ribBtn(Icons.highlight_rounded, 'Highlight', p != null ? () => _pickColor(isHighlight: true) : null),
          _ribDivider(cs),
          _ribBtn(Icons.format_align_left_rounded, 'Left', p != null ? () => _mutateActiveParagraph((b) => b.align = 'left') : null, active: p?.align == 'left'),
          _ribBtn(Icons.format_align_center_rounded, 'Center', p != null ? () => _mutateActiveParagraph((b) => b.align = 'center') : null, active: p?.align == 'center'),
          _ribBtn(Icons.format_align_right_rounded, 'Right', p != null ? () => _mutateActiveParagraph((b) => b.align = 'right') : null, active: p?.align == 'right'),
          _ribBtn(Icons.format_align_justify_rounded, 'Justify', p != null ? () => _mutateActiveParagraph((b) => b.align = 'justify') : null, active: p?.align == 'justify'),
          _ribBtn(Icons.format_textdirection_r_to_l_rounded, 'RTL / LTR', p != null ? () => _mutateActiveParagraph((b) => b.rtl = !b.rtl) : null, active: p?.rtl ?? false),
          _ribBtn(Icons.format_line_spacing_rounded, 'Line Spacing', p != null ? () => _mutateActiveParagraph((b) {
                const steps = [1.0, 1.25, 1.5, 2.0];
                final idx = steps.indexWhere((s) => (b.lineSpacing - s).abs() < 0.15);
                b.lineSpacing = steps[(idx + 1) % steps.length];
              }) : null),
          _ribBtn(Icons.format_list_bulleted_rounded, 'Bullet List', p != null ? () => _mutateActiveParagraph((b) => b.listKind = b.listKind == DocxListKind.bullet ? DocxListKind.none : DocxListKind.bullet) : null, active: p?.listKind == DocxListKind.bullet),
          _ribBtn(Icons.format_list_numbered_rounded, 'Numbered List', p != null ? () => _mutateActiveParagraph((b) => b.listKind = b.listKind == DocxListKind.number ? DocxListKind.none : DocxListKind.number) : null, active: p?.listKind == DocxListKind.number),
          _ribDivider(cs),
          _ribBtn(Icons.add_circle_outline_rounded, 'Add Paragraph', () => _insertBlockAfterActive(DocxParagraphBlock(runs: [DocxRun(text: '')], isDirty: true, isNew: true))),
          _ribBtn(Icons.table_chart_outlined, strings.officeInsertTableLabel, _insertTableDialog),
          _ribBtn(Icons.image_outlined, strings.officeInsertImageLabel, _insertImage),
          _ribBtn(Icons.insert_page_break_outlined, 'Page Break', () => _insertBlockAfterActive(DocxPageBreakBlock(isDirty: true, isNew: true))),
          _ribBtn(Icons.arrow_upward_rounded, 'Move Up', _activeIndex > 0 ? () => _moveActiveBlock(-1) : null),
          _ribBtn(Icons.arrow_downward_rounded, 'Move Down', _doc != null && _activeIndex < _doc!.blocks.length - 1 ? () => _moveActiveBlock(1) : null),
          _ribBtn(Icons.delete_outline_rounded, 'Delete Block', _doc != null && _doc!.blocks.length > 1 ? _deleteActiveBlock : null),
          _ribDivider(cs),
          _ribBtn(Icons.vertical_align_top_rounded, strings.officeHeaderFooterLabel, _headerFooterDialog),
          _ribBtn(Icons.settings_overscan_rounded, strings.officePageSetupLabel, _pageSetupDialog),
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

  Widget _buildCanvas(bool isDark, ColorScheme cs) {
    final d = _doc!;
    final sheetBg = isDark ? const Color(0xFF1A2230) : Colors.white;
    final horizontalPad = _pageView ? (d.pageSetup.marginLeftPt * 0.42).clamp(16.0, 42.0) : 14.0;
    final verticalPad = _pageView ? (d.pageSetup.marginTopPt * 0.36).clamp(16.0, 36.0) : 12.0;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_pageView && d.headerText.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              d.headerText,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
            ),
          ),
        for (int i = 0; i < d.blocks.length; i++)
          if (!_isBlockHidden(d.blocks[i], i))
            _buildBlockWidget(d.blocks[i], i, isDark, cs),
        if (_pageView && d.footerText.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(
              d.footerText,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 24),
        Center(
          child: TextButton.icon(
            onPressed: () => _insertBlockAfterActive(DocxParagraphBlock(runs: [DocxRun(text: '')], isDirty: true, isNew: true)),
            icon: const Icon(Icons.add_rounded, size: 18, color: _accent),
            label: const Text('Add paragraph', style: TextStyle(color: _accent, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );

    if (!_pageView) {
      return PinchZoomViewport(
        minScale: 0.2,
        maxScale: 8.0,
        accentColor: _accent,
        child: Container(
          color: sheetBg,
          child: SingleChildScrollView(
            controller: _scrollCtrl,
            padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: verticalPad),
            child: content,
          ),
        ),
      );
    }

    final maxW = d.pageSetup.landscape ? 820.0 : 650.0;
    return PinchZoomViewport(
      minScale: 0.2,
      maxScale: 8.0,
      accentColor: _accent,
      child: SingleChildScrollView(
        controller: _scrollCtrl,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW, minHeight: 720),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: horizontalPad, vertical: verticalPad),
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
                boxShadow: isDark
                    ? null
                    : [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 14, offset: const Offset(0, 4))],
              ),
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBlockWidget(DocxBlock block, int index, bool isDark, ColorScheme cs) {
    final active = index == _activeIndex;
    final locked = _isBlockLocked(block, index);
    if (block is DocxParagraphBlock) {
      final ctrl = _ctrlFor(index, block.plainText);
      final r = block.primaryRun;
      final isQuote = block.styleId.toLowerCase() == 'quote';
      final hLvl = block.headingLevel;
      final defaultSize = hLvl == 0 ? 22.0 : (hLvl == 1 ? 18.0 : (hLvl == 2 ? 15.0 : (hLvl == 3 ? 13.0 : 12.5)));
      final fontSize = (r.fontSize ?? defaultSize).clamp(9.0, 32.0);
      final deco = <TextDecoration>[];
      if (r.underline) deco.add(TextDecoration.underline);
      if (r.strike) deco.add(TextDecoration.lineThrough);

      final tAlign = block.align == 'center'
          ? TextAlign.center
          : (block.align == 'right' ? TextAlign.right : (block.align == 'justify' ? TextAlign.justify : TextAlign.left));

      final prefix = block.listKind == DocxListKind.bullet
          ? '• '
          : (block.listKind == DocxListKind.number ? '${_numberIndexFor(index)}. ' : '');

      return GestureDetector(
        onTap: () => setState(() => _activeIndex = index),
        child: Container(
          margin: EdgeInsets.only(bottom: block.spaceAfterPt.clamp(4.0, 18.0)),
          padding: EdgeInsets.only(
            left: isQuote ? 12 : (block.listKind != DocxListKind.none ? 14 + block.listLevel * 12.0 : 4),
            right: 4,
            top: 2,
            bottom: 2,
          ),
          decoration: BoxDecoration(
            color: r.highlight != null ? Color(r.highlight!).withValues(alpha: isDark ? 0.35 : 0.6) : null,
            border: Border(
              left: isQuote
                  ? const BorderSide(color: _accent, width: 3)
                  : (active ? BorderSide(color: _accent.withValues(alpha: 0.45), width: 2) : BorderSide.none),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (prefix.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 1, right: 6),
                  child: Text(prefix, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700, color: _accent)),
                ),
              Expanded(
                child: Directionality(
                  textDirection: block.rtl ? TextDirection.rtl : TextDirection.ltr,
                  child: TextField(
                    controller: ctrl,
                    maxLines: null,
                    readOnly: locked || widget.readOnly,
                    textAlign: tAlign,
                    onTap: () {
                      setState(() => _activeIndex = index);
                      if (locked && !widget.readOnly) _showBlockLockedNotice();
                    },
                    onChanged: (v) {
                      if (locked || widget.readOnly) return;
                      block.plainText = v;
                      if (!_dirty) setState(() => _dirty = true);
                    },
                    style: TextStyle(
                      fontSize: fontSize,
                      height: block.lineSpacing,
                      fontWeight: (r.bold || hLvl >= 0) ? FontWeight.w700 : FontWeight.w400,
                      fontStyle: (r.italic || isQuote) ? FontStyle.italic : FontStyle.normal,
                      decoration: deco.isEmpty ? TextDecoration.none : TextDecoration.combine(deco),
                      fontFamily: r.fontFamily,
                      color: r.color != null
                          ? Color(r.color!)
                          : (isDark ? Colors.white : const Color(0xFF111827)),
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      hintText: index == 0 ? 'Start typing document...' : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (block is DocxTableBlock) {
      final borderClr = block.borderColor != null ? Color(block.borderColor!) : cs.outlineVariant;
      return GestureDetector(
        onTap: () => setState(() => _activeIndex = index),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: active ? Border.all(color: _accent, width: 1.5) : null,
          ),
          child: Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Table(
                  defaultColumnWidth: const FixedColumnWidth(118),
                  border: TableBorder.all(color: borderClr, width: 0.8),
                  children: [
                    for (int r = 0; r < block.rows.length; r++)
                      TableRow(
                        children: [
                          for (int c = 0; c < block.rows[r].length; c++)
                            InkWell(
                              onTap: () {
                                if (locked) {
                                  _showBlockLockedNotice();
                                  return;
                                }
                                _editTableCellDialog(block, r, c);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                color: block.rows[r][c].shadingColor != null
                                    ? Color(block.rows[r][c].shadingColor!)
                                    : null,
                                child: Text(
                                  block.rows[r][c].text.isEmpty ? ' ' : block.rows[r][c].text,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: block.rows[r][c].bold ? FontWeight.w700 : FontWeight.w400,
                                    color: block.rows[r][c].textColor != null
                                        ? Color(block.rows[r][c].textColor!)
                                        : (isDark ? Colors.white : const Color(0xFF111827)),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              if (active)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () {
                          final cols = block.colCount;
                          setState(() {
                            block.rows.add(List.generate(cols, (_) => DocxTableCell(text: '')));
                            block.isDirty = true;
                            _dirty = true;
                          });
                        },
                        child: const Text('+ Row', style: TextStyle(fontSize: 11.5)),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            for (final row in block.rows) {
                              row.add(DocxTableCell(text: ''));
                            }
                            block.isDirty = true;
                            _dirty = true;
                          });
                        },
                        child: const Text('+ Col', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    }

    if (block is DocxImageBlock) {
      return GestureDetector(
        onTap: () => setState(() => _activeIndex = index),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: active ? Border.all(color: _accent, width: 2) : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Image.memory(
            block.bytes,
            width: block.widthPt.clamp(80.0, 480.0),
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded, size: 42),
          ),
        ),
      );
    }

    if (block is DocxPageBreakBlock) {
      return GestureDetector(
        onTap: () => setState(() => _activeIndex = index),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text('PAGE BREAK', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant, letterSpacing: 0.8)),
              ),
              const Expanded(child: Divider()),
            ],
          ),
        ),
      );
    }

    if (block is DocxUnknownBlock) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            const Icon(Icons.lock_outline_rounded, size: 15, color: Color(0xFFD97706)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${block.label} — preserved untouched on save',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  int _numberIndexFor(int blockIndex) {
    int count = 1;
    for (int i = blockIndex - 1; i >= 0; i--) {
      final b = _doc!.blocks[i];
      if (b is DocxParagraphBlock && b.listKind == DocxListKind.number) {
        count++;
      } else {
        break;
      }
    }
    return count;
  }

  Widget _buildStatusBar(bool isDark, ColorScheme cs) {
    final d = _doc!;
    final words = d.wordCount;
    final chars = d.charCount;
    final pages = (words / 300).ceil().clamp(1, 999);
    final activeStyle = _activeParagraph?.styleId ?? 'Block';
    return SafeArea(
      top: false,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF131B28) : Colors.white,
          border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45))),
        ),
        child: Row(
          children: [
            Text(activeStyle, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _accent)),
            const Spacer(),
            Text(
              'Words: $words   Chars: $chars   ~$pages pg',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: cs.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
