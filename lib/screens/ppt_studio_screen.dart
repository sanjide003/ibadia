import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/file_layer_prefs_service.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/ooxml_pptx_engine.dart';
import '../services/studio_pdf_export.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/standalone_apps_sheet.dart';
import '../widgets/studio_canvas_controls.dart';
import '../widgets/web_pwa_widgets.dart';

class PptStudioScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;
  final Uint8List? initialBytes;
  final bool isNewUnsaved;
  final bool readOnly;

  const PptStudioScreen({
    super.key,
    required this.item,
    required this.initialMeta,
    this.initialBytes,
    this.isNewUnsaved = false,
    this.readOnly = false,
  });

  @override
  ConsumerState<PptStudioScreen> createState() => _PptStudioScreenState();
}

class _PptStudioScreenState extends ConsumerState<PptStudioScreen> {
  static const Color _accent = Color(0xFFC2410C);

  late MediaItemMeta _meta;
  OoxmlPptxDeck? _deck;
  bool _loading = true;
  bool _saving = false;
  bool _legacyFallback = false;
  bool _dirty = false;
  bool _showNotes = false;

  int _slideIndex = 0;
  int? _selectedElIndex;
  bool _cropMode = false;
  bool _isDraggingElement = false;
  bool _focusMode = false;
  bool _isLandscape = false;
  bool _showNudgePad = false;
  double _nudgeStep = 5.0;
  double? _snapGuideX;
  double? _snapGuideY;
  PptxDeckSnapshot? _focusStartSnapshot;
  final List<PptxDeckSnapshot> _undoStack = [];
  final List<PptxDeckSnapshot> _redoStack = [];
  static const int _maxHistory = 40;
  PptxElement? _copiedElement;
  bool _exportSlideNumbers = true;
  FileLayerPrefs _layerPrefs = const FileLayerPrefs();
  final TextEditingController _notesCtrl = TextEditingController();

  static const List<Color> _palette = [
    Color(0xFFFFFFFF),
    Color(0xFFF8FAFC),
    Color(0xFF0F172A),
    Color(0xFF1E293B),
    Color(0xFF064E3B),
    Color(0xFF1E3A8A),
    Color(0xFF7C2D12),
    Color(0xFFC2410C),
    Color(0xFF047857),
    Color(0xFF1D4ED8),
    Color(0xFFD97706),
    Color(0xFFB91C1C),
    Color(0xFF6D28D9),
    Color(0xFF111827),
    Color(0xFFFEF3C7),
    Color(0xFFDBEAFE),
  ];

  PptxSlideModel get _slide => _deck!.slides[_slideIndex];

  PptxElement? get _selectedEl {
    final i = _selectedElIndex;
    if (_deck == null || i == null || i < 0 || i >= _slide.elements.length) return null;
    return _slide.elements[i];
  }

  @override
  void initState() {
    super.initState();
    _meta = widget.initialMeta;
    _dirty = widget.isNewUnsaved;
    _loadLayerPrefs();
    _loadDeck();
  }

  Future<void> _loadLayerPrefs() async {
    final loaded = await FileLayerPrefsService.instance.load(widget.item.stableKey);
    if (!mounted) return;
    setState(() => _layerPrefs = loaded);
  }

  String _layerIdFor(PptxElement el) => 'ppt_${_slide.sldId}_${el.id}';

  bool _isElHidden(PptxElement el) => _layerPrefs.hiddenIds.contains(_layerIdFor(el));

  bool _isElLocked(PptxElement el) => _layerPrefs.lockedIds.contains(_layerIdFor(el));

  void _showLockedNotice() {
    showTopForegroundNotice(
      context,
      message: 'Element is locked. Unlock it in Layers.',
      textDirection: ref.read(stringsProvider).textDirection,
      icon: Icons.lock_rounded,
    );
  }

  Future<void> _toggleElHide(PptxElement el) async {
    final updated = await FileLayerPrefsService.instance
        .toggleHide(widget.item.stableKey, _layerIdFor(el));
    if (!mounted) return;
    setState(() {
      _layerPrefs = updated;
      if (_isElHidden(el) && _selectedEl?.id == el.id) {
        _selectedElIndex = null;
        _cropMode = false;
      }
    });
  }

  Future<void> _toggleElLock(PptxElement el) async {
    final updated = await FileLayerPrefsService.instance
        .toggleLock(widget.item.stableKey, _layerIdFor(el));
    if (!mounted) return;
    setState(() {
      _layerPrefs = updated;
      if (_isElLocked(el) && _selectedEl?.id == el.id) {
        _cropMode = false;
      }
    });
  }

  Future<void> _openLayersSheet() async {
    final deck = _deck;
    if (deck == null) return;
    // Show top-most canvas layer first.
    final indices = List<int>.generate(_slide.elements.length, (i) => i).reversed.toList();
    final entries = <StudioLayerEntry>[
      for (final idx in indices)
        () {
          final el = _slide.elements[idx];
          final String title;
          final String subtitle;
          final IconData icon;
          if (el is PptxTextElement) {
            final clean = el.text.trim().replaceAll('\n', ' ');
            title = clean.isEmpty
                ? (el.shapeType != PptxShapeType.none ? 'Shape (${el.shapeType.name})' : 'Text Box')
                : clean;
            subtitle = el.shapeType != PptxShapeType.none ? 'Shape' : 'Text · ${el.fontSizePt.round()}pt';
            icon = el.shapeType != PptxShapeType.none ? Icons.category_outlined : Icons.text_fields_rounded;
          } else if (el is PptxImageElement) {
            title = el.hasCrop ? 'Image (Cropped)' : 'Image';
            subtitle = '${el.widthPt.round()} × ${el.heightPt.round()} pt';
            icon = Icons.image_outlined;
          } else if (el is PptxTableElement) {
            title = 'Table';
            subtitle = '${el.rows.length} rows';
            icon = Icons.table_chart_outlined;
          } else if (el is PptxUnknownElement) {
            title = el.label;
            subtitle = 'Preserved XML';
            icon = Icons.shield_outlined;
          } else {
            title = 'Element';
            subtitle = '';
            icon = Icons.layers_outlined;
          }
          final id = _layerIdFor(el);
          return StudioLayerEntry(
            id: '$idx',
            title: title,
            subtitle: subtitle,
            icon: icon,
            isHidden: _layerPrefs.hiddenIds.contains(id),
            isLocked: _layerPrefs.lockedIds.contains(id),
            isSelected: idx == _selectedElIndex,
            canReorder: true,
            canDelete: true,
          );
        }(),
    ];

    await showUnifiedLayersSheet(
      context,
      title: 'Slide ${_slideIndex + 1} Layers',
      accent: _accent,
      entries: entries,
      emptyMessage: 'No elements on this slide yet.',
      onSelect: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= _slide.elements.length) return;
        final el = _slide.elements[idx];
        _enterSelection(idx, lockFocus: !_isElLocked(el));
      },
      onToggleHide: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= _slide.elements.length) return;
        _toggleElHide(_slide.elements[idx]);
      },
      onToggleLock: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= _slide.elements.length) return;
        _toggleElLock(_slide.elements[idx]);
      },
      // In reversed list, "Move up" means bring forward (+1 in elements list).
      onMoveUp: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= _slide.elements.length - 1) return;
        _pushUndo();
        setState(() {
          final el = _slide.elements.removeAt(idx);
          _slide.elements.insert(idx + 1, el);
          _selectedElIndex = idx + 1;
          _slide.isDirty = true;
          _dirty = true;
        });
      },
      onMoveDown: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx <= 0 || idx >= _slide.elements.length) return;
        _pushUndo();
        setState(() {
          final el = _slide.elements.removeAt(idx);
          _slide.elements.insert(idx - 1, el);
          _selectedElIndex = idx - 1;
          _slide.isDirty = true;
          _dirty = true;
        });
      },
      onDelete: (id) {
        final idx = int.tryParse(id);
        if (idx == null || idx < 0 || idx >= _slide.elements.length) return;
        if (_isElLocked(_slide.elements[idx])) {
          _showLockedNotice();
          return;
        }
        _pushUndo();
        setState(() {
          _slide.elements.removeAt(idx);
          _selectedElIndex = null;
          _focusMode = false;
          _focusStartSnapshot = null;
          _showNudgePad = false;
          _cropMode = false;
          _slide.isDirty = true;
          _dirty = true;
        });
      },
    );
  }

  void _pushUndo([PptxDeckSnapshot? preSnapshot]) {
    final deck = _deck;
    if (deck == null) return;
    final snap = preSnapshot ?? deck.captureSnapshot(_slideIndex, _selectedElIndex);
    _undoStack.add(snap);
    if (_undoStack.length > _maxHistory) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _undo() {
    final deck = _deck;
    if (deck == null || _undoStack.isEmpty) return;
    final current = deck.captureSnapshot(_slideIndex, _selectedElIndex);
    _redoStack.add(current);
    final prev = _undoStack.removeLast();
    setState(() {
      deck.restoreSnapshot(prev);
      _slideIndex = prev.slideIndex.clamp(0, deck.slides.length - 1);
      _selectedElIndex = prev.selectedElIndex != null &&
              prev.selectedElIndex! < deck.slides[_slideIndex].elements.length
          ? prev.selectedElIndex
          : null;
      _focusMode = false;
      _focusStartSnapshot = null;
      _cropMode = false;
      _showNudgePad = false;
      _snapGuideX = null;
      _snapGuideY = null;
      _dirty = true;
    });
    _syncNotesController();
  }

  void _redo() {
    final deck = _deck;
    if (deck == null || _redoStack.isEmpty) return;
    final current = deck.captureSnapshot(_slideIndex, _selectedElIndex);
    _undoStack.add(current);
    final next = _redoStack.removeLast();
    setState(() {
      deck.restoreSnapshot(next);
      _slideIndex = next.slideIndex.clamp(0, deck.slides.length - 1);
      _selectedElIndex = next.selectedElIndex != null &&
              next.selectedElIndex! < deck.slides[_slideIndex].elements.length
          ? next.selectedElIndex
          : null;
      _focusMode = false;
      _focusStartSnapshot = null;
      _cropMode = false;
      _showNudgePad = false;
      _snapGuideX = null;
      _snapGuideY = null;
      _dirty = true;
    });
    _syncNotesController();
  }

  void _enterSelection(int index, {bool lockFocus = true}) {
    final deck = _deck;
    if (deck == null || index < 0 || index >= _slide.elements.length) return;
    final el = _slide.elements[index];
    final canFocus = lockFocus && !_isElLocked(el);
    setState(() {
      if (_selectedElIndex != index) {
        _cropMode = false;
      }
      _selectedElIndex = index;
      if (canFocus && !_focusMode) {
        _focusStartSnapshot = deck.captureSnapshot(_slideIndex, index);
        _focusMode = true;
      } else if (!canFocus) {
        _focusMode = false;
        _focusStartSnapshot = null;
        _showNudgePad = false;
      }
    });
  }

  void _confirmFocusEdit() {
    if (!_focusMode) return;
    final startSnap = _focusStartSnapshot;
    if (startSnap != null) {
      _pushUndo(startSnap);
    }
    setState(() {
      _focusMode = false;
      _focusStartSnapshot = null;
      _cropMode = false;
      _showNudgePad = false;
      _snapGuideX = null;
      _snapGuideY = null;
    });
  }

  void _cancelFocusEdit() {
    final deck = _deck;
    final startSnap = _focusStartSnapshot;
    if (deck != null && startSnap != null) {
      setState(() {
        deck.restoreSnapshot(startSnap);
        _slideIndex = startSnap.slideIndex.clamp(0, deck.slides.length - 1);
        _selectedElIndex = null;
        _focusMode = false;
        _focusStartSnapshot = null;
        _cropMode = false;
        _showNudgePad = false;
        _snapGuideX = null;
        _snapGuideY = null;
      });
      _syncNotesController();
    } else {
      setState(() {
        _focusMode = false;
        _focusStartSnapshot = null;
        _selectedElIndex = null;
        _cropMode = false;
        _showNudgePad = false;
        _snapGuideX = null;
        _snapGuideY = null;
      });
    }
  }

  Future<void> _toggleLandscape() async {
    final next = !_isLandscape;
    setState(() => _isLandscape = next);
    if (next) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  @override
  void dispose() {
    if (_isLandscape) {
      SystemChrome.setPreferredOrientations(const []);
    }
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDeck() async {
    final ext = widget.item.effectiveExtension.toLowerCase();
    if (ext == 'ppt') {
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
      final deck = (bytes == null || bytes.isEmpty)
          ? OoxmlPptxDeck.blank()
          : OoxmlPptxDeck.parsePptx(bytes);
      if (!mounted) return;
      setState(() {
        _deck = deck;
        _slideIndex = 0;
        _selectedElIndex = null;
        _loading = false;
      });
      _syncNotesController();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _deck = OoxmlPptxDeck.blank();
        _loading = false;
      });
      _syncNotesController();
    }
  }

  void _syncNotesController() {
    if (_deck == null) return;
    _notesCtrl.text = _slide.notes;
    _notesCtrl.selection = TextSelection.collapsed(offset: _notesCtrl.text.length);
  }

  void _selectSlide(int idx) {
    if (_focusMode) _confirmFocusEdit();
    setState(() {
      _slideIndex = idx.clamp(0, _deck!.slides.length - 1);
      _selectedElIndex = null;
      _cropMode = false;
      _showNudgePad = false;
      _snapGuideX = null;
      _snapGuideY = null;
    });
    _syncNotesController();
  }

  void _addSlide() {
    _pushUndo();
    setState(() {
      _deck!.addBlankSlide();
      _slideIndex = _deck!.slides.length - 1;
      _selectedElIndex = null;
      _focusMode = false;
      _focusStartSnapshot = null;
      _dirty = true;
    });
    _syncNotesController();
  }

  void _duplicateSlide() {
    _pushUndo();
    setState(() {
      _deck!.duplicateSlide(_slideIndex);
      _slideIndex = (_slideIndex + 1).clamp(0, _deck!.slides.length - 1);
      _selectedElIndex = null;
      _focusMode = false;
      _focusStartSnapshot = null;
      _dirty = true;
    });
    _syncNotesController();
  }

  void _deleteSlide() {
    if (_deck!.slides.length <= 1) return;
    _pushUndo();
    setState(() {
      _deck!.slides.removeAt(_slideIndex);
      _deck!.orderDirty = true;
      _slideIndex = _slideIndex.clamp(0, _deck!.slides.length - 1);
      _selectedElIndex = null;
      _focusMode = false;
      _focusStartSnapshot = null;
      _dirty = true;
    });
    _syncNotesController();
  }

  void _reorderSlide(int delta) {
    final target = _slideIndex + delta;
    if (target < 0 || target >= _deck!.slides.length) return;
    _pushUndo();
    setState(() {
      final s = _deck!.slides.removeAt(_slideIndex);
      _deck!.slides.insert(target, s);
      _deck!.orderDirty = true;
      _slideIndex = target;
      _dirty = true;
    });
  }

  void _insertTextBox() {
    _pushUndo();
    final el = PptxTextElement(
      id: '${DateTime.now().millisecondsSinceEpoch % 100000}',
      xPt: 90,
      yPt: 140,
      widthPt: 340,
      heightPt: 80,
      text: 'New Text Box',
      fontSizePt: 20,
      textColor: _isDarkColor(_slide.bgColor) ? 0xFFFFFFFF : 0xFF111827,
      isDirty: true,
      isNew: true,
    );
    setState(() {
      _slide.elements.add(el);
      _slide.isDirty = true;
      _selectedElIndex = _slide.elements.length - 1;
      _dirty = true;
    });
  }

  Future<void> _insertShapeDialog() async {
    const shapes = [
      ('Rectangle', PptxShapeType.rect),
      ('Rounded Box', PptxShapeType.roundRect),
      ('Circle / Ellipse', PptxShapeType.ellipse),
      ('Triangle', PptxShapeType.triangle),
      ('Arrow', PptxShapeType.arrow),
      ('Line', PptxShapeType.line),
    ];
    final chosen = await showDialog<PptxShapeType>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(ref.read(stringsProvider).officeInsertShapeLabel),
        children: [
          for (final s in shapes)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, s.$2),
              child: Text(s.$1),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    _pushUndo();
    final el = PptxTextElement(
      id: '${DateTime.now().millisecondsSinceEpoch % 100000}',
      xPt: 180,
      yPt: 140,
      widthPt: chosen == PptxShapeType.line ? 220 : 140,
      heightPt: chosen == PptxShapeType.line ? 16 : 95,
      text: '',
      fillColor: chosen == PptxShapeType.line ? null : _accent.toARGB32(),
      strokeColor: chosen == PptxShapeType.line ? _accent.toARGB32() : null,
      strokeWidthPt: chosen == PptxShapeType.line ? 3 : 1,
      textColor: 0xFFFFFFFF,
      align: 'center',
      shapeType: chosen,
      isDirty: true,
      isNew: true,
    );
    setState(() {
      _slide.elements.add(el);
      _slide.isDirty = true;
      _selectedElIndex = _slide.elements.length - 1;
      _dirty = true;
    });
  }

  Future<void> _insertImage() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final ext = picked.name.contains('.') ? picked.name.split('.').last : 'png';
      _pushUndo();
      setState(() {
        _deck!.addImageToSlide(_slide, bytes, ext: ext, widthPt: 250, heightPt: 165);
        _selectedElIndex = _slide.elements.length - 1;
        _dirty = true;
      });
    } catch (_) {}
  }

  void _insertTable() {
    _pushUndo();
    final el = PptxTableElement(
      id: '${DateTime.now().millisecondsSinceEpoch % 100000}',
      xPt: 90,
      yPt: 120,
      widthPt: 460,
      heightPt: 160,
      rows: [
        [
          PptxTableCell(text: 'Item', bold: true, bgColor: 0xFFFFEDD5),
          PptxTableCell(text: 'Value', bold: true, bgColor: 0xFFFFEDD5),
          PptxTableCell(text: 'Notes', bold: true, bgColor: 0xFFFFEDD5),
        ],
        [
          PptxTableCell(text: 'Row 1'),
          PptxTableCell(text: '100'),
          PptxTableCell(text: '—'),
        ],
        [
          PptxTableCell(text: 'Row 2'),
          PptxTableCell(text: '200'),
          PptxTableCell(text: '—'),
        ],
      ],
      isDirty: true,
      isNew: true,
    );
    setState(() {
      _slide.elements.add(el);
      _slide.isDirty = true;
      _selectedElIndex = _slide.elements.length - 1;
      _dirty = true;
    });
  }

  Future<void> _pickColorDialog({
    required String title,
    required void Function(int argb) onPicked,
    bool allowClear = false,
    VoidCallback? onClear,
  }) async {
    final chosen = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in _palette)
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
          if (allowClear)
            TextButton(onPressed: () => Navigator.pop(ctx, -1), child: const Text('Clear')),
          TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Cancel')),
        ],
      ),
    );
    if (chosen == null) return;
    if (chosen == -1) {
      onClear?.call();
    } else {
      onPicked(chosen);
    }
  }

  Future<void> _editTextElementDialog(PptxTextElement el) async {
    final ctrl = TextEditingController(text: el.text);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Text'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 6,
          decoration: const InputDecoration(border: OutlineInputBorder()),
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
      if (!_focusMode) _pushUndo();
      setState(() {
        el.text = ctrl.text;
        el.isDirty = true;
        _slide.isDirty = true;
        _dirty = true;
      });
    }
    ctrl.dispose();
  }

  Future<void> _editTableCellDialog(PptxTableElement tbl, int r, int c) async {
    final cell = tbl.rows[r][c];
    final ctrl = TextEditingController(text: cell.text);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Table Cell R${r + 1} C${c + 1}'),
        content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(border: OutlineInputBorder())),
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
      if (!_focusMode) _pushUndo();
      setState(() {
        cell.text = ctrl.text;
        tbl.isDirty = true;
        _slide.isDirty = true;
        _dirty = true;
      });
    }
    ctrl.dispose();
  }

  void _bringLayer(int delta) {
    final idx = _selectedElIndex;
    if (idx == null) return;
    final target = idx + delta;
    if (target < 0 || target >= _slide.elements.length) return;
    if (!_focusMode) _pushUndo();
    setState(() {
      final el = _slide.elements.removeAt(idx);
      _slide.elements.insert(target, el);
      _selectedElIndex = target;
      _slide.isDirty = true;
      _dirty = true;
    });
  }

  void _duplicateSelectedElement() {
    final el = _selectedEl;
    if (el == null) return;
    _pushUndo();
    final PptxElement copy;
    if (el is PptxImageElement) {
      copy = _deck!.pasteImageToSlide(_slide, el);
    } else {
      copy = el.deepCopy()
        ..id = '${DateTime.now().millisecondsSinceEpoch % 100000}'
        ..xPt += 18
        ..yPt += 18
        ..groupId = null
        ..isDirty = true
        ..isNew = true;
      _slide.elements.add(copy);
    }
    setState(() {
      _selectedElIndex = _slide.elements.length - 1;
      _focusMode = false;
      _focusStartSnapshot = null;
      _slide.isDirty = true;
      _dirty = true;
    });
  }

  void _copySelectedElement() {
    final el = _selectedEl;
    if (el == null) return;
    setState(() => _copiedElement = el.deepCopy());
    showTopForegroundNotice(
      context,
      message: 'Copied! Tap Paste on any slide.',
      textDirection: ref.read(stringsProvider).textDirection,
      icon: Icons.content_copy_rounded,
    );
  }

  void _pasteCopiedElement() {
    final src = _copiedElement;
    if (src == null || _deck == null) return;
    _pushUndo();
    if (src is PptxImageElement) {
      _deck!.pasteImageToSlide(_slide, src);
    } else {
      final maxX = _deck!.slideWidthPt > 20 ? _deck!.slideWidthPt - 20.0 : 0.0;
      final maxY = _deck!.slideHeightPt > 20 ? _deck!.slideHeightPt - 20.0 : 0.0;
      final copy = src.deepCopy()
        ..id = '${DateTime.now().millisecondsSinceEpoch % 100000}'
        ..xPt = (src.xPt + 18.0).clamp(0.0, maxX).toDouble()
        ..yPt = (src.yPt + 18.0).clamp(0.0, maxY).toDouble()
        ..groupId = null
        ..isDirty = true
        ..isNew = true;
      _slide.elements.add(copy);
    }
    setState(() {
      _selectedElIndex = _slide.elements.length - 1;
      _slide.isDirty = true;
      _dirty = true;
    });
  }

  Future<void> _editOpacityDialog(PptxElement el) async {
    double val = el.opacity.clamp(0.05, 1.0);
    final applied = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Element Opacity'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${(val * 100).round()}%',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              Slider(
                value: val,
                min: 0.05,
                max: 1.0,
                activeColor: _accent,
                onChanged: (v) => setDlg(() => val = v),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _accent),
              onPressed: () => Navigator.pop(ctx, val),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (applied == null) return;
    if (!_focusMode) _pushUndo();
    setState(() {
      el.opacity = applied;
      el.isDirty = true;
      _slide.isDirty = true;
      _dirty = true;
    });
  }

  void _nudgeSelected(double dxPt, double dyPt) {
    final el = _selectedEl;
    if (el == null || _isElLocked(el)) return;
    if (!_focusMode) _pushUndo();
    setState(() {
      el.xPt += dxPt;
      el.yPt += dyPt;
      _updateSnapGuides(el);
      el.isDirty = true;
      _slide.isDirty = true;
      _dirty = true;
    });
  }

  void _updateSnapGuides(PptxElement el) {
    final deck = _deck;
    if (deck == null) return;
    final cx = el.xPt + el.widthPt / 2.0;
    final cy = el.yPt + el.heightPt / 2.0;
    final slideCx = deck.slideWidthPt / 2.0;
    final slideCy = deck.slideHeightPt / 2.0;
    double? gx;
    double? gy;
    if ((cx - slideCx).abs() < 6.0) {
      el.xPt = slideCx - el.widthPt / 2.0;
      gx = slideCx;
    } else if ((el.xPt - 24.0).abs() < 4.0) {
      el.xPt = 24.0;
      gx = 24.0;
    }
    if ((cy - slideCy).abs() < 6.0) {
      el.yPt = slideCy - el.heightPt / 2.0;
      gy = slideCy;
    } else if ((el.yPt - 24.0).abs() < 4.0) {
      el.yPt = 24.0;
      gy = 24.0;
    }
    _snapGuideX = gx;
    _snapGuideY = gy;
  }

  void _deleteSelectedElement() {
    final idx = _selectedElIndex;
    if (idx == null) return;
    if (_isElLocked(_slide.elements[idx])) {
      _showLockedNotice();
      return;
    }
    _pushUndo();
    setState(() {
      _slide.elements.removeAt(idx);
      _selectedElIndex = null;
      _focusMode = false;
      _focusStartSnapshot = null;
      _showNudgePad = false;
      _cropMode = false;
      _slide.isDirty = true;
      _dirty = true;
    });
  }

  void _openPresenterMode() {
    final deck = _deck;
    if (deck == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PptPresenterMode(
          deck: deck,
          initialIndex: _slideIndex,
          strings: ref.read(stringsProvider),
        ),
      ),
    );
  }

  Future<void> _saveDeck() async {
    final deck = _deck;
    if (deck == null || _saving) return;
    final strings = ref.read(stringsProvider);
    final complexMsg = deck.complexFeatures.isNotEmpty
        ? strings.officeComplexSaveWarning(deck.complexFeatures.join(', '))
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
      final bytes = deck.saveToBytes();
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

  Future<void> _showExportSheet() async {
    final deck = _deck;
    if (deck == null) return;
    if (_focusMode) _confirmFocusEdit();
    bool includeNums = _exportSlideNumbers;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Export Presentation',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Saves into Download/Ibadia/AnyFile/${_deckFolderLabel()}/',
                  style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: _accent,
                  title: const Text('Include Slide Numbers'),
                  subtitle: const Text('Adds crisp slide numbering (e.g. 1 / 12) when missing'),
                  value: includeNums,
                  onChanged: (v) => setSheet(() => includeNums = v),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf_rounded, color: _accent),
                  title: const Text('Export PDF (All Slides)'),
                  subtitle: Text('${deck.slides.length} slides · High-res layout & crops'),
                  onTap: () => Navigator.pop(ctx, 'pdf_all'),
                ),
                ListTile(
                  leading: const Icon(Icons.image_rounded, color: _accent),
                  title: Text('Export Current Slide as PNG (Slide ${_slideIndex + 1})'),
                  subtitle: const Text('Single numbered PNG inside deck folder'),
                  onTap: () => Navigator.pop(ctx, 'png_one'),
                ),
                ListTile(
                  leading: const Icon(Icons.collections_rounded, color: _accent),
                  title: const Text('Export All Slides as PNG Images'),
                  subtitle: Text('${deck.slides.length} numbered PNG files inside deck folder'),
                  onTap: () => Navigator.pop(ctx, 'png_all'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => _exportSlideNumbers = includeNums);
    await _runDeckExport(choice, includeSlideNumbers: includeNums);
  }

  String _deckFolderLabel() {
    final name = widget.item.name;
    final dot = name.lastIndexOf('.');
    final base = dot > 0 ? name.substring(0, dot) : name;
    final clean = base
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    return clean.isEmpty ? 'presentation' : clean;
  }

  Future<void> _runDeckExport(String mode, {required bool includeSlideNumbers}) async {
    final deck = _deck;
    if (deck == null) return;
    final strings = ref.read(stringsProvider);
    final total = mode == 'png_one' ? 1 : deck.slides.length;
    final progress = ValueNotifier<int>(0);

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (_, done, __) => Row(
            children: [
              const CircularProgressIndicator(color: _accent),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  mode == 'pdf_all'
                      ? 'Rendering PDF slide $done / $total...'
                      : 'Exporting PNG slide $done / $total...',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    bool ok = false;
    try {
      if (mode == 'pdf_all') {
        ok = await StudioPdfExport.exportPptxDeck(
          title: widget.item.name,
          deck: deck,
          includeSlideNumbers: includeSlideNumbers,
          hiddenLayerIds: _layerPrefs.hiddenIds,
          onProgress: (d, _) => progress.value = d,
        );
      } else if (mode == 'png_one') {
        ok = await StudioPdfExport.exportPptxSlidesAsPng(
          title: widget.item.name,
          deck: deck,
          slideIndices: [_slideIndex],
          includeSlideNumbers: includeSlideNumbers,
          hiddenLayerIds: _layerPrefs.hiddenIds,
          onProgress: (d, _) => progress.value = d,
        );
      } else {
        ok = await StudioPdfExport.exportPptxSlidesAsPng(
          title: widget.item.name,
          deck: deck,
          includeSlideNumbers: includeSlideNumbers,
          hiddenLayerIds: _layerPrefs.hiddenIds,
          onProgress: (d, _) => progress.value = d,
        );
      }
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      progress.dispose();
    }

    if (!mounted) return;
    final folder = 'Download/Ibadia/AnyFile/${_deckFolderLabel()}';
    showTopForegroundNotice(
      context,
      message: ok
          ? (mode == 'pdf_all'
              ? 'PDF saved to $folder/'
              : 'PNG saved to $folder/')
          : strings.anyFileSaveFailed,
      textDirection: strings.textDirection,
      icon: ok ? Icons.check_circle_rounded : Icons.error_outline_rounded,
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

  bool _isDarkColor(int argb) {
    final c = Color(argb);
    return c.computeLuminance() < 0.4;
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;

    return Directionality(
      textDirection: strings.textDirection,
      child: Scaffold(
        backgroundColor: isDark ? const Color(0xFF100E0D) : const Color(0xFFF3F4F6),
        appBar: AppBar(
          backgroundColor: isDark ? const Color(0xFF2B170E) : _accent,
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
                    : (_dirty ? 'Unsaved changes' : 'PowerPoint Studio'),
                style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.82)),
              ),
            ],
          ),
          actions: [
            if (!widget.readOnly) ...[
              IconButton(
                tooltip: 'Undo',
                icon: const Icon(Icons.undo_rounded, size: 20),
                onPressed: _deck == null || _undoStack.isEmpty ? null : _undo,
              ),
              IconButton(
                tooltip: 'Redo',
                icon: const Icon(Icons.redo_rounded, size: 20),
                onPressed: _deck == null || _redoStack.isEmpty ? null : _redo,
              ),
            ],
            IconButton(
              tooltip: _isLandscape ? 'Portrait View' : 'Landscape View',
              icon: Icon(
                _isLandscape ? Icons.stay_current_portrait_rounded : Icons.screen_rotation_rounded,
                size: 19,
              ),
              onPressed: _deck == null ? null : _toggleLandscape,
            ),
            if (!widget.readOnly)
              IconButton(
                tooltip: 'Layers',
                icon: const Icon(Icons.layers_rounded, size: 20),
                onPressed: _deck == null ? null : _openLayersSheet,
              ),
            IconButton(
              tooltip: 'Export PDF / PNG',
              icon: const Icon(Icons.file_download_rounded, size: 21),
              onPressed: _deck == null ? null : _showExportSheet,
            ),
            PopupMenuButton<String>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              onSelected: (v) {
                if (v == 'present') _openPresenterMode();
                if (v == 'star') _toggleStar();
                if (v == 'share') _shareFile();
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'present',
                  child: Row(children: [
                    const Icon(Icons.play_arrow_rounded, size: 20),
                    const SizedBox(width: 8),
                    Text(strings.officePresentLabel),
                  ]),
                ),
                PopupMenuItem(
                  value: 'star',
                  child: Row(children: [
                    Icon(_meta.isStarred ? Icons.star_rounded : Icons.star_border_rounded,
                        size: 20, color: _meta.isStarred ? const Color(0xFFFBBF24) : null),
                    const SizedBox(width: 8),
                    Text(_meta.isStarred ? strings.mediaUnstarLabel : strings.mediaStarLabel),
                  ]),
                ),
                const PopupMenuItem(
                  value: 'share',
                  child: Row(children: [
                    Icon(Icons.share_rounded, size: 19),
                    SizedBox(width: 8),
                    Text('Share'),
                  ]),
                ),
              ],
            ),
            if (widget.readOnly)
              TextButton.icon(
                onPressed: () => launchFullAnyFileStudio(
                  context,
                  textDirection: strings.textDirection,
                  featureLabel: 'PowerPoint Editor',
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
                onPressed: _deck == null || _saving ? null : _saveDeck,
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: _accent))
            : _legacyFallback
                ? _buildLegacyFallback(strings, cs)
                : Column(
                    children: [
                      if (!widget.readOnly && _focusMode && _selectedEl != null) _buildFocusEditBar(isDark),
                      if (!_focusMode && _deck!.complexFeatures.isNotEmpty) _buildComplexBanner(strings, isDark),
                      if (!widget.readOnly) _buildToolbar(strings, isDark, cs),
                      Expanded(
                        child: Stack(
                          children: [
                            _buildSlideStage(isDark),
                            if (!widget.readOnly && _showNudgePad && _selectedEl != null && !_isElLocked(_selectedEl!))
                              Positioned(
                                right: 12,
                                bottom: 12,
                                child: _buildNudgePad(isDark, cs),
                              ),
                          ],
                        ),
                      ),
                      if (!widget.readOnly && _selectedEl != null) _buildSelectionBar(isDark, cs),
                      _buildThumbStrip(strings, isDark, cs),
                      if (_showNotes) _buildNotesPanel(strings, isDark, cs),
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
            const Icon(Icons.slideshow_rounded, size: 56, color: _accent),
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
              '${strings.officeComplexPreservedPrefix}: ${_deck!.complexFeatures.join(', ')}',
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

  Widget _buildFocusEditBar(bool isDark) {
    final el = _selectedEl!;
    final info = 'Editing · X:${el.xPt.round()} Y:${el.yPt.round()} · ${el.widthPt.round()}×${el.heightPt.round()}pt';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFF0F172A),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Row(
        children: [
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFFCA5A5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 34),
            ),
            onPressed: _cancelFocusEdit,
            icon: const Icon(Icons.close_rounded, size: 19),
            label: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          ),
          Expanded(
            child: Text(
              _cropMode ? 'Crop Mode · Drag black handles' : info,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF047857),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              minimumSize: const Size(0, 34),
            ),
            onPressed: _confirmFocusEdit,
            icon: const Icon(Icons.check_rounded, size: 19),
            label: const Text('Done', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _buildNudgePad(bool isDark, ColorScheme cs) {
    final el = _selectedEl!;
    final bg = isDark ? const Color(0xE61C1917) : const Color(0xF5FFFFFF);
    void cycleStep() {
      setState(() {
        if (_nudgeStep == 1.0) {
          _nudgeStep = 5.0;
        } else if (_nudgeStep == 5.0) {
          _nudgeStep = 10.0;
        } else {
          _nudgeStep = 1.0;
        }
      });
    }

    Widget dBtn(IconData icon, String tip, VoidCallback onTap) => InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 20, color: _accent),
          ),
        );

    return Material(
      color: bg,
      elevation: 8,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _accent.withValues(alpha: 0.35)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${el.xPt.round()}, ${el.yPt.round()} pt',
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: cycleStep,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: _accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${_nudgeStep.round()}pt',
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  onTap: () => setState(() => _showNudgePad = false),
                  child: const Icon(Icons.close_rounded, size: 16),
                ),
              ],
            ),
            const SizedBox(height: 6),
            dBtn(Icons.keyboard_arrow_up_rounded, 'Up', () => _nudgeSelected(0, -_nudgeStep)),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                dBtn(Icons.keyboard_arrow_left_rounded, 'Left', () => _nudgeSelected(-_nudgeStep, 0)),
                const SizedBox(width: 4),
                dBtn(Icons.rotate_left_rounded, 'Rotate -15°', () {
                  if (!_focusMode) _pushUndo();
                  setState(() {
                    el.rotationDeg = (el.rotationDeg - 15) % 360;
                    el.isDirty = true;
                    _slide.isDirty = true;
                    _dirty = true;
                  });
                }),
                const SizedBox(width: 4),
                dBtn(Icons.keyboard_arrow_right_rounded, 'Right', () => _nudgeSelected(_nudgeStep, 0)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                dBtn(Icons.center_focus_strong_rounded, 'Center Slide', () {
                  if (!_focusMode) _pushUndo();
                  setState(() {
                    el.xPt = (_deck!.slideWidthPt - el.widthPt) / 2;
                    el.yPt = (_deck!.slideHeightPt - el.heightPt) / 2;
                    el.isDirty = true;
                    _slide.isDirty = true;
                    _dirty = true;
                  });
                }),
                const SizedBox(width: 4),
                dBtn(Icons.keyboard_arrow_down_rounded, 'Down', () => _nudgeSelected(0, _nudgeStep)),
                const SizedBox(width: 4),
                dBtn(Icons.rotate_right_rounded, 'Rotate +15°', () {
                  if (!_focusMode) _pushUndo();
                  setState(() {
                    el.rotationDeg = (el.rotationDeg + 15) % 360;
                    el.isDirty = true;
                    _slide.isDirty = true;
                    _dirty = true;
                  });
                }),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar(AppStrings strings, bool isDark, ColorScheme cs) {
    return Container(
      height: _isLandscape ? 40 : 46,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1714) : Colors.white,
        border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: [
          _tbBtn(Icons.text_fields_rounded, strings.officeInsertTextBoxLabel, _insertTextBox),
          _tbBtn(Icons.category_outlined, strings.officeInsertShapeLabel, _insertShapeDialog),
          _tbBtn(Icons.image_outlined, strings.officeInsertImageLabel, _insertImage),
          _tbBtn(Icons.table_chart_outlined, strings.officeInsertTableLabel, _insertTable),
          if (_copiedElement != null)
            _tbBtn(Icons.content_paste_rounded, 'Paste Element', _pasteCopiedElement, active: true),
          _tbBtn(Icons.format_color_fill_rounded, strings.officeBgColorLabel, () {
            _pickColorDialog(
              title: strings.officeBgColorLabel,
              onPicked: (argb) {
                _pushUndo();
                setState(() {
                  _slide.bgColor = argb;
                  _slide.bgGradientEnd = null;
                  _slide.bgDirty = true;
                  _slide.isDirty = true;
                  _dirty = true;
                });
              },
            );
          }),
          _tbBtn(
            Icons.pin_outlined,
            'Slide Number Footer',
            () {
              _pushUndo();
              setState(() {
                _slide.showSlideNumber = !_slide.showSlideNumber;
                _dirty = true;
              });
            },
            active: _slide.showSlideNumber,
          ),
          _tbBtn(Icons.speaker_notes_outlined, strings.officeNotesLabel, () => setState(() => _showNotes = !_showNotes), active: _showNotes),
          _tbBtn(Icons.copy_rounded, strings.officeDuplicateSlideLabel, _duplicateSlide),
          _tbBtn(Icons.arrow_back_rounded, 'Move Slide Left', _slideIndex > 0 ? () => _reorderSlide(-1) : null),
          _tbBtn(Icons.arrow_forward_rounded, 'Move Slide Right', _slideIndex < _deck!.slides.length - 1 ? () => _reorderSlide(1) : null),
          _tbBtn(Icons.delete_outline_rounded, strings.officeDeleteSlideLabel, _deck!.slides.length > 1 ? _deleteSlide : null),
        ],
      ),
    );
  }

  Widget _tbBtn(IconData icon, String tip, VoidCallback? onTap, {bool active = false}) {
    return Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          width: 42,
          height: 36,
          margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 1.5),
          decoration: BoxDecoration(
            color: active ? _accent.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 20,
            color: onTap == null
                ? Colors.grey.withValues(alpha: 0.4)
                : (active ? _accent : Theme.of(context).colorScheme.onSurface),
          ),
        ),
      ),
    );
  }

  Widget _buildSlideStage(bool isDark) {
    return PinchZoomViewport(
      minScale: 0.2,
      maxScale: 8.0,
      panEnabled: !_isDraggingElement,
      accentColor: _accent,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _focusMode
            ? null
            : () => setState(() {
                  _selectedElIndex = null;
                  _cropMode = false;
                  _showNudgePad = false;
                }),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: AspectRatio(
              aspectRatio: _deck!.aspectRatio,
              child: LayoutBuilder(
                builder: (_, constraints) {
                  final scaleX = constraints.maxWidth / _deck!.slideWidthPt;
                  final scaleY = constraints.maxHeight / _deck!.slideHeightPt;
                  final hasSlideNumEl = _slide.elements.any((e) => e.isSlideNumber);
                  return Container(
                    decoration: BoxDecoration(
                      color: Color(_slide.bgColor),
                      gradient: _slide.bgGradientEnd != null
                          ? LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(_slide.bgColor), Color(_slide.bgGradientEnd!)],
                            )
                          : null,
                      borderRadius: BorderRadius.circular(4),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (_slide.bgImageBytes != null)
                            Positioned.fill(
                              child: Image.memory(_slide.bgImageBytes!, fit: BoxFit.cover),
                            ),
                          for (int i = 0; i < _slide.elements.length; i++)
                            if (!_isElHidden(_slide.elements[i]))
                              _buildSlideElement(_slide.elements[i], i, scaleX, scaleY),
                          if (_slide.showSlideNumber && !hasSlideNumEl)
                            Positioned(
                              right: 12 * scaleX,
                              bottom: 8 * scaleY,
                              child: IgnorePointer(
                                child: Container(
                                  padding: EdgeInsets.symmetric(horizontal: 6 * scaleX, vertical: 2 * scaleY),
                                  decoration: BoxDecoration(
                                    color: _isDarkColor(_slide.bgColor)
                                        ? Colors.black.withValues(alpha: 0.38)
                                        : Colors.white.withValues(alpha: 0.8),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${_slideIndex + 1} / ${_deck!.slides.length}',
                                    style: TextStyle(
                                      fontSize: (10.5 * scaleY).clamp(7.0, 14.0),
                                      fontWeight: FontWeight.w700,
                                      color: _isDarkColor(_slide.bgColor) ? Colors.white : const Color(0xFF1E293B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_snapGuideX != null)
                            Positioned(
                              left: _snapGuideX! * scaleX,
                              top: 0,
                              bottom: 0,
                              child: IgnorePointer(
                                child: Container(width: 1.2, color: const Color(0xFF0EA5E9)),
                              ),
                            ),
                          if (_snapGuideY != null)
                            Positioned(
                              top: _snapGuideY! * scaleY,
                              left: 0,
                              right: 0,
                              child: IgnorePointer(
                                child: Container(height: 1.2, color: const Color(0xFF0EA5E9)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSlideElement(PptxElement el, int index, double scaleX, double scaleY) {
    final selected = index == _selectedElIndex;
    final locked = _isElLocked(el);
    final blockedByFocus = _focusMode && !selected;
    final isCropping = selected && _cropMode && el is PptxImageElement && !locked;
    final left = el.xPt * scaleX;
    final top = el.yPt * scaleY;
    final w = math.max(20.0, el.widthPt * scaleX);
    final h = math.max(16.0, el.heightPt * scaleY);

    Widget content;
    if (el is PptxTextElement) {
      content = _renderTextShape(el, scaleY);
    } else if (el is PptxImageElement) {
      content = _renderCroppedImage(el, showFullGhost: isCropping);
    } else if (el is PptxTableElement) {
      content = _renderTable(el, scaleY);
    } else if (el is PptxUnknownElement) {
      content = Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFD97706).withValues(alpha: 0.12),
          border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.5)),
        ),
        child: Text(
          el.label,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: (11 * scaleY).clamp(8.0, 14.0), fontWeight: FontWeight.w600, color: const Color(0xFF92400E)),
        ),
      );
    } else {
      content = const SizedBox.shrink();
    }

    if (el.flipH || el.flipV) {
      content = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(el.flipH ? -1.0 : 1.0, el.flipV ? -1.0 : 1.0, 1.0),
        child: content,
      );
    }

    if (el.opacity < 0.995) {
      content = Opacity(opacity: el.opacity.clamp(0.05, 1.0), child: content);
    }

    if (blockedByFocus) {
      content = Opacity(opacity: 0.42, child: content);
    }

    return Positioned(
      left: left,
      top: top,
      width: w,
      height: h,
      child: IgnorePointer(
        ignoring: blockedByFocus,
        child: Transform.rotate(
          angle: el.rotationDeg * math.pi / 180.0,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.readOnly
                ? null
                : () {
                    if (_focusMode) return;
                    _enterSelection(index, lockFocus: !locked);
                  },
            onDoubleTap: widget.readOnly
                ? null
                : () {
                    if (locked) {
                      _showLockedNotice();
                      return;
                    }
                    if (el is PptxTextElement) {
                      _editTextElementDialog(el);
                    } else if (el is PptxImageElement) {
                      if (!_focusMode) _enterSelection(index, lockFocus: true);
                      setState(() => _cropMode = !_cropMode);
                    }
                  },
            onPanStart: widget.readOnly
                ? null
                : (_) {
              if (locked) {
                _showLockedNotice();
                return;
              }
              if (!selected && !_focusMode) {
                _enterSelection(index, lockFocus: true);
              }
              setState(() => _isDraggingElement = true);
            },
            onPanUpdate: (d) {
              if (widget.readOnly || locked || blockedByFocus) return;
              setState(() {
                el.xPt += d.delta.dx / scaleX;
                el.yPt += d.delta.dy / scaleY;
                _updateSnapGuides(el);
                el.isDirty = true;
                _slide.isDirty = true;
                _dirty = true;
              });
            },
            onPanEnd: (_) {
              if (_isDraggingElement || _snapGuideX != null || _snapGuideY != null) {
                setState(() {
                  _isDraggingElement = false;
                  _snapGuideX = null;
                  _snapGuideY = null;
                });
              }
            },
            onPanCancel: () {
              if (_isDraggingElement || _snapGuideX != null || _snapGuideY != null) {
                setState(() {
                  _isDraggingElement = false;
                  _snapGuideX = null;
                  _snapGuideY = null;
                });
              }
            },
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
              Container(
                decoration: selected
                    ? BoxDecoration(
                        border: Border.all(
                          color: locked
                              ? const Color(0xFFD97706)
                              : (isCropping ? const Color(0xFF111827) : _accent),
                          width: isCropping ? 2.2 : 1.8,
                        ),
                      )
                    : null,
                child: content,
              ),
              if (selected && locked)
                Positioned(
                  right: 2,
                  top: 2,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Icon(Icons.lock_rounded, size: 12, color: Colors.white),
                  ),
                ),
              if (selected && !locked) ..._buildResizeOrCropHandles(el, scaleX, scaleY, isCropping),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _renderCroppedImage(PptxImageElement el, {bool showFullGhost = false}) {
    if (!el.hasCrop && !showFullGhost) {
      return Image.memory(
        el.bytes,
        fit: BoxFit.fill,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded),
      );
    }
    final visW = (1.0 - el.cropL - el.cropR).clamp(0.08, 1.0);
    final visH = (1.0 - el.cropT - el.cropB).clamp(0.08, 1.0);
    return LayoutBuilder(
      builder: (_, box) {
        final fullW = box.maxWidth / visW;
        final fullH = box.maxHeight / visH;
        final offX = -el.cropL * fullW;
        final offY = -el.cropT * fullH;
        final img = Image.memory(
          el.bytes,
          width: fullW,
          height: fullH,
          fit: BoxFit.fill,
          errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded),
        );
        if (showFullGhost) {
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: offX,
                top: offY,
                width: fullW,
                height: fullH,
                child: Opacity(opacity: 0.3, child: img),
              ),
              Positioned.fill(
                child: ClipRect(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: offX,
                        top: offY,
                        width: fullW,
                        height: fullH,
                        child: Image.memory(
                          el.bytes,
                          width: fullW,
                          height: fullH,
                          fit: BoxFit.fill,
                          errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        return ClipRect(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: offX,
                top: offY,
                width: fullW,
                height: fullH,
                child: img,
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildResizeOrCropHandles(
    PptxElement el,
    double scaleX,
    double scaleY,
    bool isCropping,
  ) {
    final handleColor = isCropping ? const Color(0xFF111827) : _accent;
    void applyResize(DragUpdateDetails d, {bool left = false, bool right = false, bool top = false, bool bottom = false}) {
      final dxPt = d.delta.dx / scaleX;
      final dyPt = d.delta.dy / scaleY;
      setState(() {
        if (isCropping && el is PptxImageElement) {
          final fracX = dxPt / math.max(12.0, el.widthPt);
          final fracY = dyPt / math.max(12.0, el.heightPt);
          if (left) {
            el.cropL = (el.cropL + fracX * 0.6).clamp(0.0, 0.85 - el.cropR);
          }
          if (right) {
            el.cropR = (el.cropR - fracX * 0.6).clamp(0.0, 0.85 - el.cropL);
          }
          if (top) {
            el.cropT = (el.cropT + fracY * 0.6).clamp(0.0, 0.85 - el.cropB);
          }
          if (bottom) {
            el.cropB = (el.cropB - fracY * 0.6).clamp(0.0, 0.85 - el.cropT);
          }
        } else {
          if (left) {
            final newW = (el.widthPt - dxPt).clamp(24.0, _deck!.slideWidthPt);
            final applied = el.widthPt - newW;
            el.xPt += applied;
            el.widthPt = newW;
          }
          if (right) {
            el.widthPt = (el.widthPt + dxPt).clamp(24.0, _deck!.slideWidthPt);
          }
          if (top) {
            final newH = (el.heightPt - dyPt).clamp(18.0, _deck!.slideHeightPt);
            final applied = el.heightPt - newH;
            el.yPt += applied;
            el.heightPt = newH;
          }
          if (bottom) {
            el.heightPt = (el.heightPt + dyPt).clamp(18.0, _deck!.slideHeightPt);
          }
        }
        el.isDirty = true;
        _slide.isDirty = true;
        _dirty = true;
      });
    }

    Widget makeHandle({
      double? left,
      double? right,
      double? top,
      double? bottom,
      bool alignHCenter = false,
      bool alignVCenter = false,
      bool isCorner = true,
      required void Function(DragUpdateDetails) onDrag,
    }) {
      const hit = 26.0;
      final visualW = isCorner ? 12.0 : (alignHCenter ? 18.0 : 6.0);
      final visualH = isCorner ? 12.0 : (alignVCenter ? 18.0 : 6.0);
      final child = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => setState(() => _isDraggingElement = true),
        onPanUpdate: onDrag,
        onPanEnd: (_) => setState(() => _isDraggingElement = false),
        onPanCancel: () => setState(() => _isDraggingElement = false),
        child: SizedBox(
          width: hit,
          height: hit,
          child: Center(
            child: Container(
              width: visualW,
              height: visualH,
              decoration: BoxDecoration(
                color: isCropping ? const Color(0xFF111827) : Colors.white,
                shape: isCorner && !isCropping ? BoxShape.circle : BoxShape.rectangle,
                borderRadius: isCorner && !isCropping ? null : BorderRadius.circular(2),
                border: Border.all(
                  color: isCropping ? Colors.white : handleColor,
                  width: 2,
                ),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2)],
              ),
            ),
          ),
        ),
      );
      if (alignHCenter) {
        return Positioned(
          left: 0,
          right: 0,
          top: top,
          bottom: bottom,
          child: Center(child: child),
        );
      }
      if (alignVCenter) {
        return Positioned(
          top: 0,
          bottom: 0,
          left: left,
          right: right,
          child: Center(child: child),
        );
      }
      return Positioned(left: left, right: right, top: top, bottom: bottom, child: child);
    }

    const offset = -13.0;
    return [
      // 4 corners
      makeHandle(left: offset, top: offset, onDrag: (d) => applyResize(d, left: true, top: true)),
      makeHandle(right: offset, top: offset, onDrag: (d) => applyResize(d, right: true, top: true)),
      makeHandle(left: offset, bottom: offset, onDrag: (d) => applyResize(d, left: true, bottom: true)),
      makeHandle(right: offset, bottom: offset, onDrag: (d) => applyResize(d, right: true, bottom: true)),
      // 4 side edges (stretch/crop independently from any side)
      makeHandle(top: offset, alignHCenter: true, isCorner: false, onDrag: (d) => applyResize(d, top: true)),
      makeHandle(bottom: offset, alignHCenter: true, isCorner: false, onDrag: (d) => applyResize(d, bottom: true)),
      makeHandle(left: offset, alignVCenter: true, isCorner: false, onDrag: (d) => applyResize(d, left: true)),
      makeHandle(right: offset, alignVCenter: true, isCorner: false, onDrag: (d) => applyResize(d, right: true)),
    ];
  }

  Widget _renderTextShape(PptxTextElement el, double scaleY) {
    final tAlign = el.align == 'center'
        ? TextAlign.center
        : (el.align == 'right' ? TextAlign.right : TextAlign.left);
    final fill = el.fillColor != null ? Color(el.fillColor!) : null;
    final stroke = el.strokeColor != null ? Color(el.strokeColor!) : null;

    if (el.shapeType == PptxShapeType.line) {
      return Center(
        child: Container(
          height: (el.strokeWidthPt * scaleY).clamp(1.5, 8.0),
          color: stroke ?? Color(el.textColor),
        ),
      );
    }

    BoxDecoration? dec;
    if (el.shapeType == PptxShapeType.ellipse) {
      dec = BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: stroke != null ? Border.all(color: stroke, width: (el.strokeWidthPt * scaleY).clamp(0.8, 4.0)) : null,
      );
    } else if (fill != null || stroke != null) {
      dec = BoxDecoration(
        color: fill,
        borderRadius: el.shapeType == PptxShapeType.roundRect ? BorderRadius.circular(10 * scaleY) : null,
        border: stroke != null ? Border.all(color: stroke, width: (el.strokeWidthPt * scaleY).clamp(0.8, 4.0)) : null,
      );
    }

    final rawText = el.isSlideNumber ? '${_slideIndex + 1}' : el.text;
    final displayText = el.bullets && rawText.isNotEmpty
        ? rawText.split('\n').map((l) => l.trim().isEmpty ? '' : '• $l').join('\n')
        : rawText;

    return Container(
      decoration: dec,
      padding: EdgeInsets.symmetric(horizontal: 4 * scaleY, vertical: 2 * scaleY),
      alignment: el.shapeType != PptxShapeType.none && el.align == 'center'
          ? Alignment.center
          : Alignment.topLeft,
      child: displayText.isEmpty
          ? null
          : Directionality(
              textDirection: el.rtl ? TextDirection.rtl : TextDirection.ltr,
              child: Text(
                displayText,
                textAlign: tAlign,
                style: TextStyle(
                  fontSize: (el.fontSizePt * scaleY).clamp(7.0, 54.0),
                  fontWeight: el.bold ? FontWeight.w700 : FontWeight.w400,
                  fontStyle: el.italic ? FontStyle.italic : FontStyle.normal,
                  decoration: el.underline ? TextDecoration.underline : TextDecoration.none,
                  color: Color(el.textColor),
                  height: 1.2,
                ),
              ),
            ),
    );
  }

  Widget _renderTable(PptxTableElement el, double scaleY) {
    return Table(
      border: TableBorder.all(color: Colors.grey.shade400, width: 0.7),
      children: [
        for (int r = 0; r < el.rows.length; r++)
          TableRow(
            children: [
              for (int c = 0; c < el.rows[r].length; c++)
                GestureDetector(
                  onTap: () => _editTableCellDialog(el, r, c),
                  child: Container(
                    padding: EdgeInsets.all(4 * scaleY),
                    color: el.rows[r][c].bgColor != null ? Color(el.rows[r][c].bgColor!) : Colors.white.withValues(alpha: 0.9),
                    child: Text(
                      el.rows[r][c].text,
                      style: TextStyle(
                        fontSize: (12 * scaleY).clamp(7.0, 18.0),
                        fontWeight: el.rows[r][c].bold ? FontWeight.w700 : FontWeight.w400,
                        color: Color(el.rows[r][c].textColor),
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildSelectionBar(bool isDark, ColorScheme cs) {
    final el = _selectedEl!;
    final txt = el is PptxTextElement ? el : null;
    final img = el is PptxImageElement ? el : null;
    final locked = _isElLocked(el);
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF231814) : const Color(0xFFFFF7ED),
        border: Border(top: BorderSide(color: _accent.withValues(alpha: 0.35))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: [
          _tbBtn(
            locked ? Icons.lock_rounded : Icons.lock_open_rounded,
            locked ? 'Unlock Element' : 'Lock Element',
            () => _toggleElLock(el),
            active: locked,
          ),
          if (img != null && !locked) ...[
            _tbBtn(
              Icons.crop_rounded,
              _cropMode ? 'Done Cropping' : 'Crop Image',
              () => setState(() => _cropMode = !_cropMode),
              active: _cropMode,
            ),
            if (img.hasCrop)
              _tbBtn(
                Icons.crop_free_rounded,
                'Reset Crop',
                () => setState(() {
                  img.cropL = 0;
                  img.cropT = 0;
                  img.cropR = 0;
                  img.cropB = 0;
                  img.isDirty = true;
                  _slide.isDirty = true;
                  _dirty = true;
                }),
              ),
          ],
          if (txt != null && !locked) ...[
            _tbBtn(Icons.edit_rounded, 'Edit Text', () => _editTextElementDialog(txt)),
            _tbBtn(Icons.text_decrease_rounded, 'Smaller', () => setState(() {
                  txt.fontSizePt = (txt.fontSizePt - 2).clamp(8, 80);
                  txt.isDirty = true;
                  _slide.isDirty = true;
                  _dirty = true;
                })),
            _tbBtn(Icons.text_increase_rounded, 'Larger', () => setState(() {
                  txt.fontSizePt = (txt.fontSizePt + 2).clamp(8, 80);
                  txt.isDirty = true;
                  _slide.isDirty = true;
                  _dirty = true;
                })),
            _tbBtn(Icons.format_bold_rounded, 'Bold', () => setState(() {
                  txt.bold = !txt.bold;
                  txt.isDirty = true;
                  _slide.isDirty = true;
                  _dirty = true;
                }), active: txt.bold),
            _tbBtn(Icons.format_italic_rounded, 'Italic', () => setState(() {
                  txt.italic = !txt.italic;
                  txt.isDirty = true;
                  _slide.isDirty = true;
                  _dirty = true;
                }), active: txt.italic),
            _tbBtn(Icons.format_color_text_rounded, 'Text Color', () => _pickColorDialog(
                  title: 'Text Color',
                  onPicked: (argb) => setState(() {
                    txt.textColor = argb;
                    txt.isDirty = true;
                    _slide.isDirty = true;
                    _dirty = true;
                  }),
                )),
            _tbBtn(Icons.format_color_fill_rounded, 'Shape Fill', () => _pickColorDialog(
                  title: 'Shape Fill',
                  allowClear: true,
                  onClear: () => setState(() {
                    txt.fillColor = null;
                    txt.isDirty = true;
                    _slide.isDirty = true;
                    _dirty = true;
                  }),
                  onPicked: (argb) => setState(() {
                    txt.fillColor = argb;
                    txt.isDirty = true;
                    _slide.isDirty = true;
                    _dirty = true;
                  }),
                )),
            _tbBtn(Icons.format_align_left_rounded, 'Left', () => setState(() {
                  txt.align = 'left';
                  txt.isDirty = true;
                  _dirty = true;
                }), active: txt.align == 'left'),
            _tbBtn(Icons.format_align_center_rounded, 'Center', () => setState(() {
                  txt.align = 'center';
                  txt.isDirty = true;
                  _dirty = true;
                }), active: txt.align == 'center'),
            _tbBtn(Icons.format_align_right_rounded, 'Right', () => setState(() {
                  txt.align = 'right';
                  txt.isDirty = true;
                  _dirty = true;
                }), active: txt.align == 'right'),
            _tbBtn(Icons.format_list_bulleted_rounded, 'Bullets', () => setState(() {
                  txt.bullets = !txt.bullets;
                  txt.isDirty = true;
                  _dirty = true;
                }), active: txt.bullets),
          ],
          if (!locked) ...[
            _tbBtn(
              Icons.open_with_rounded,
              'Precision Nudge Pad',
              () => setState(() => _showNudgePad = !_showNudgePad),
              active: _showNudgePad,
            ),
            _tbBtn(Icons.rotate_right_rounded, 'Rotate 15°', () => setState(() {
                  el.rotationDeg = (el.rotationDeg + 15) % 360;
                  el.isDirty = true;
                  _slide.isDirty = true;
                  _dirty = true;
                })),
            _tbBtn(Icons.flip_rounded, 'Flip Horizontal', () => setState(() {
                  el.flipH = !el.flipH;
                  el.isDirty = true;
                  _slide.isDirty = true;
                  _dirty = true;
                }), active: el.flipH),
            _tbBtn(Icons.swap_vert_rounded, 'Flip Vertical', () => setState(() {
                  el.flipV = !el.flipV;
                  el.isDirty = true;
                  _slide.isDirty = true;
                  _dirty = true;
                }), active: el.flipV),
            _tbBtn(Icons.opacity_rounded, 'Opacity', () => _editOpacityDialog(el)),
          ],
          _tbBtn(Icons.flip_to_front_rounded, 'Bring Forward', () => _bringLayer(1)),
          _tbBtn(Icons.flip_to_back_rounded, 'Send Back', () => _bringLayer(-1)),
          _tbBtn(Icons.content_copy_rounded, 'Copy Element', _copySelectedElement),
          _tbBtn(Icons.copy_rounded, 'Duplicate', _duplicateSelectedElement),
          _tbBtn(Icons.delete_outline_rounded, 'Delete Element', _deleteSelectedElement),
        ],
      ),
    );
  }

  Widget _buildThumbStrip(AppStrings strings, bool isDark, ColorScheme cs) {
    return SafeArea(
      top: _showNotes,
      bottom: !_showNotes,
      child: Container(
        height: _isLandscape ? 54 : 76,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF191412) : Colors.white,
          border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45))),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Add Slide',
              icon: const Icon(Icons.add_circle_outline_rounded, color: _accent, size: 26),
              onPressed: _addSlide,
            ),
            Expanded(
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                itemCount: _deck!.slides.length,
                itemBuilder: (_, i) {
                  final s = _deck!.slides[i];
                  final active = i == _slideIndex;
                  return GestureDetector(
                    onTap: () => _selectSlide(i),
                    child: Container(
                      width: 96,
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Color(s.bgColor),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: active ? _accent : cs.outlineVariant.withValues(alpha: 0.6),
                          width: active ? 2.4 : 1,
                        ),
                      ),
                      child: Stack(
                        children: [
                          Text(
                            s.summaryTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: _isDarkColor(s.bgColor) ? Colors.white : const Color(0xFF111827),
                            ),
                          ),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: active ? _accent : Colors.grey,
                              ),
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

  Widget _buildNotesPanel(AppStrings strings, bool isDark, ColorScheme cs) {
    return SafeArea(
      top: false,
      child: Container(
        height: 86,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF141110) : const Color(0xFFFAFAFA),
          border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5))),
        ),
        child: TextField(
          controller: _notesCtrl,
          maxLines: null,
          expands: true,
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: '${strings.officeNotesLabel} (Slide ${_slideIndex + 1})...',
          ),
          onChanged: (v) {
            _slide.notes = v;
            _slide.notesDirty = true;
            if (!_dirty) setState(() => _dirty = true);
          },
        ),
      ),
    );
  }
}

/// Full-screen landscape Presenter Mode with laser pointer, ink annotations,
/// blackout screen, timer, jump grid, and speaker notes overlay.
class _PptPresenterMode extends StatefulWidget {
  final OoxmlPptxDeck deck;
  final int initialIndex;
  final AppStrings strings;

  const _PptPresenterMode({
    required this.deck,
    required this.initialIndex,
    required this.strings,
  });

  @override
  State<_PptPresenterMode> createState() => _PptPresenterModeState();
}

class _PptPresenterModeState extends State<_PptPresenterMode> {
  late PageController _pageCtrl;
  late int _current;
  bool _blackout = false;
  bool _showControls = true;
  bool _showNotes = false;
  bool _laserMode = false;
  bool _inkMode = false;
  Offset? _laserPos;
  final List<List<Offset>> _inkStrokes = [];
  Timer? _timer;
  int _elapsedSec = 0;

  @override
  void initState() {
    super.initState();
    _current = widget.initialIndex.clamp(0, widget.deck.slides.length - 1);
    _pageCtrl = PageController(initialPage: _current);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSec++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageCtrl.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  String _fmtTimer() {
    final m = (_elapsedSec ~/ 60).toString().padLeft(2, '0');
    final s = (_elapsedSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final slide = widget.deck.slides[_current];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: _blackout
                ? GestureDetector(
                    onTap: () => setState(() => _blackout = false),
                    child: const ColoredBox(color: Colors.black),
                  )
                : GestureDetector(
                    onTap: () => setState(() => _showControls = !_showControls),
                    onPanStart: (_laserMode || _inkMode)
                        ? (d) {
                            setState(() {
                              if (_laserMode) _laserPos = d.localPosition;
                              if (_inkMode) _inkStrokes.add([d.localPosition]);
                            });
                          }
                        : null,
                    onPanUpdate: (_laserMode || _inkMode)
                        ? (d) {
                            setState(() {
                              if (_laserMode) _laserPos = d.localPosition;
                              if (_inkMode && _inkStrokes.isNotEmpty) {
                                _inkStrokes.last.add(d.localPosition);
                              }
                            });
                          }
                        : null,
                    onPanEnd: _laserMode ? (_) => setState(() => _laserPos = null) : null,
                    child: PageView.builder(
                      controller: _pageCtrl,
                      physics: (_laserMode || _inkMode)
                          ? const NeverScrollableScrollPhysics()
                          : const PageScrollPhysics(),
                      itemCount: widget.deck.slides.length,
                      onPageChanged: (i) => setState(() {
                        _current = i;
                        _inkStrokes.clear();
                      }),
                      itemBuilder: (_, i) => _PresenterSlideView(
                        deck: widget.deck,
                        slide: widget.deck.slides[i],
                        slideIndex: i,
                      ),
                    ),
                  ),
          ),
          if (_inkStrokes.isNotEmpty)
            IgnorePointer(
              child: CustomPaint(
                size: Size.infinite,
                painter: _PresenterInkPainter(strokes: _inkStrokes),
              ),
            ),
          if (_laserPos != null)
            Positioned(
              left: _laserPos!.dx - 9,
              top: _laserPos!.dy - 9,
              child: IgnorePointer(
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: Colors.redAccent,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Colors.red.withValues(alpha: 0.8), blurRadius: 14, spreadRadius: 4)],
                  ),
                ),
              ),
            ),
          if (_showNotes && slide.notes.trim().isNotEmpty)
            Positioned(
              left: 24,
              right: 24,
              bottom: 64,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(slide.notes, style: const TextStyle(color: Colors.white, fontSize: 13)),
              ),
            ),
          if (_showControls)
            Positioned(
              left: 16,
              right: 16,
              bottom: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Text('${_current + 1} / ${widget.deck.slides.length}   ${_fmtTimer()}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
                    const Spacer(),
                    IconButton(
                      tooltip: widget.strings.officeLaserLabel,
                      icon: Icon(Icons.fiber_manual_record_rounded, color: _laserMode ? Colors.redAccent : Colors.white70, size: 20),
                      onPressed: () => setState(() {
                        _laserMode = !_laserMode;
                        if (_laserMode) _inkMode = false;
                      }),
                    ),
                    IconButton(
                      tooltip: 'Ink',
                      icon: Icon(Icons.draw_rounded, color: _inkMode ? const Color(0xFFFBBF24) : Colors.white70, size: 20),
                      onPressed: () => setState(() {
                        _inkMode = !_inkMode;
                        if (_inkMode) _laserMode = false;
                      }),
                    ),
                    if (_inkStrokes.isNotEmpty)
                      IconButton(
                        tooltip: 'Clear Ink',
                        icon: const Icon(Icons.cleaning_services_rounded, color: Colors.white70, size: 19),
                        onPressed: () => setState(() => _inkStrokes.clear()),
                      ),
                    IconButton(
                      tooltip: widget.strings.officeNotesLabel,
                      icon: Icon(Icons.speaker_notes_rounded, color: _showNotes ? Colors.amber : Colors.white70, size: 20),
                      onPressed: () => setState(() => _showNotes = !_showNotes),
                    ),
                    IconButton(
                      tooltip: widget.strings.officeBlackScreenLabel,
                      icon: Icon(Icons.brightness_2_rounded, color: _blackout ? Colors.amber : Colors.white70, size: 20),
                      onPressed: () => setState(() => _blackout = !_blackout),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PresenterSlideView extends StatelessWidget {
  final OoxmlPptxDeck deck;
  final PptxSlideModel slide;
  final int slideIndex;

  const _PresenterSlideView({
    required this.deck,
    required this.slide,
    required this.slideIndex,
  });

  @override
  Widget build(BuildContext context) {
    final hasNumEl = slide.elements.any((e) => e.isSlideNumber);
    return Center(
      child: AspectRatio(
        aspectRatio: deck.aspectRatio,
        child: LayoutBuilder(
          builder: (_, constraints) {
            final sx = constraints.maxWidth / deck.slideWidthPt;
            final sy = constraints.maxHeight / deck.slideHeightPt;
            return Container(
              decoration: BoxDecoration(
                color: Color(slide.bgColor),
                gradient: slide.bgGradientEnd != null
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(slide.bgColor), Color(slide.bgGradientEnd!)],
                      )
                    : null,
              ),
              child: Stack(
                children: [
                  if (slide.bgImageBytes != null)
                    Positioned.fill(child: Image.memory(slide.bgImageBytes!, fit: BoxFit.cover)),
                  for (final el in slide.elements)
                    Positioned(
                      left: el.xPt * sx,
                      top: el.yPt * sy,
                      width: math.max(20.0, el.widthPt * sx),
                      height: math.max(16.0, el.heightPt * sy),
                      child: Opacity(
                        opacity: el.opacity.clamp(0.05, 1.0),
                        child: Transform.rotate(
                          angle: el.rotationDeg * math.pi / 180.0,
                          child: Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.diagonal3Values(
                              el.flipH ? -1.0 : 1.0,
                              el.flipV ? -1.0 : 1.0,
                              1.0,
                            ),
                            child: el is PptxTextElement
                                ? Container(
                                    color: el.fillColor != null ? Color(el.fillColor!) : null,
                                    child: Text(
                                      el.bullets && (el.isSlideNumber ? '${slideIndex + 1}' : el.text).isNotEmpty
                                          ? (el.isSlideNumber ? '${slideIndex + 1}' : el.text)
                                              .split('\n')
                                              .map((l) => '• $l')
                                              .join('\n')
                                          : (el.isSlideNumber ? '${slideIndex + 1}' : el.text),
                                      textAlign: el.align == 'center'
                                          ? TextAlign.center
                                          : (el.align == 'right' ? TextAlign.right : TextAlign.left),
                                      style: TextStyle(
                                        fontSize: (el.fontSizePt * sy).clamp(8.0, 72.0),
                                        fontWeight: el.bold ? FontWeight.w700 : FontWeight.w400,
                                        fontStyle: el.italic ? FontStyle.italic : FontStyle.normal,
                                        color: Color(el.textColor),
                                      ),
                                    ),
                                  )
                                : (el is PptxImageElement
                                    ? (!el.hasCrop
                                        ? Image.memory(el.bytes, fit: BoxFit.fill)
                                        : LayoutBuilder(
                                            builder: (_, b) {
                                              final vw = (1.0 - el.cropL - el.cropR).clamp(0.08, 1.0);
                                              final vh = (1.0 - el.cropT - el.cropB).clamp(0.08, 1.0);
                                              final fw = b.maxWidth / vw;
                                              final fh = b.maxHeight / vh;
                                              return ClipRect(
                                                child: Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    Positioned(
                                                      left: -el.cropL * fw,
                                                      top: -el.cropT * fh,
                                                      width: fw,
                                                      height: fh,
                                                      child: Image.memory(el.bytes, width: fw, height: fh, fit: BoxFit.fill),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            },
                                          ))
                                    : const SizedBox.shrink()),
                          ),
                        ),
                      ),
                    ),
                  if (slide.showSlideNumber && !hasNumEl)
                    Positioned(
                      right: 12 * sx,
                      bottom: 8 * sy,
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 6 * sx, vertical: 2 * sy),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${slideIndex + 1} / ${deck.slides.length}',
                          style: TextStyle(
                            fontSize: (10.5 * sy).clamp(7.0, 14.0),
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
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
    );
  }
}

class _PresenterInkPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  const _PresenterInkPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFFF453A)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length < 2) continue;
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (int i = 1; i < s.length; i++) {
        path.lineTo(s[i].dx, s[i].dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _PresenterInkPainter oldDelegate) => true;
}
