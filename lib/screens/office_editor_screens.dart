import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/media_library_models.dart';
import 'excel_studio_screen.dart';
import 'ppt_studio_screen.dart';
import 'word_studio_screen.dart';

export 'excel_studio_screen.dart';
export 'ppt_studio_screen.dart';
export 'word_studio_screen.dart';

/// Backward-compatible wrapper routing Excel & CSV files into the dedicated
/// zero-damage offline [ExcelStudioScreen].
class ExcelEditorScreen extends StatelessWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;
  final Uint8List? initialBytes;
  final bool isNewUnsaved;
  final bool readOnly;

  const ExcelEditorScreen({
    super.key,
    required this.item,
    required this.initialMeta,
    this.initialBytes,
    this.isNewUnsaved = false,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedBytes = initialBytes ??
        (item.webBytes != null && item.webBytes!.isNotEmpty
            ? Uint8List.fromList(item.webBytes!)
            : null);
    return ExcelStudioScreen(
      item: item,
      initialMeta: initialMeta,
      initialBytes: resolvedBytes,
      isNewUnsaved: isNewUnsaved,
      readOnly: readOnly,
    );
  }
}

/// Backward-compatible wrapper routing Word & text documents into the dedicated
/// zero-damage offline [WordStudioScreen].
class WordTextEditorScreen extends StatelessWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;
  final Uint8List? initialBytes;
  final bool isNewUnsaved;
  final bool readOnly;

  const WordTextEditorScreen({
    super.key,
    required this.item,
    required this.initialMeta,
    this.initialBytes,
    this.isNewUnsaved = false,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedBytes = initialBytes ??
        (item.webBytes != null && item.webBytes!.isNotEmpty
            ? Uint8List.fromList(item.webBytes!)
            : null);
    return WordStudioScreen(
      item: item,
      initialMeta: initialMeta,
      initialBytes: resolvedBytes,
      isNewUnsaved: isNewUnsaved,
      readOnly: readOnly,
    );
  }
}

/// Backward-compatible wrapper routing PowerPoint decks into the dedicated
/// zero-damage offline [PptStudioScreen].
class PptViewerEditorScreen extends StatelessWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;
  final Uint8List? initialBytes;
  final bool isNewUnsaved;
  final bool readOnly;

  const PptViewerEditorScreen({
    super.key,
    required this.item,
    required this.initialMeta,
    this.initialBytes,
    this.isNewUnsaved = false,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedBytes = initialBytes ??
        (item.webBytes != null && item.webBytes!.isNotEmpty
            ? Uint8List.fromList(item.webBytes!)
            : null);
    return PptStudioScreen(
      item: item,
      initialMeta: initialMeta,
      initialBytes: resolvedBytes,
      isNewUnsaved: isNewUnsaved,
      readOnly: readOnly,
    );
  }
}
