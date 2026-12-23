import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import 'web_pwa_widgets.dart';

Future<String?> showMediaRenameDialog(
  BuildContext context, {
  required AppStrings strings,
  required String title,
  required String currentName,
}) async {
  final ctrl = TextEditingController(text: currentName);
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: strings.textDirection,
      child: AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => Navigator.pop(ctx, ctrl.text),
          decoration: InputDecoration(
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.closeLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(strings.whiteboardDoneLabel),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
  if (result == null) return null;
  final trimmed = result.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Returns ordered `(folder, depth)` pairs representing the full nested folder tree.
List<({MediaFolder folder, int depth, String pathLabel})> flattenFolderTree(
  List<MediaFolder> all,
) {
  final result = <({MediaFolder folder, int depth, String pathLabel})>[];
  final visited = <String>{};

  void visit(String? parentId, int depth, String prefix) {
    final kids = all
        .where((f) => (f.parentId ?? '') == (parentId ?? ''))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final k in kids) {
      if (!visited.add(k.id)) continue;
      final full = prefix.isEmpty ? k.name : '$prefix / ${k.name}';
      result.add((folder: k, depth: depth, pathLabel: full));
      visit(k.id, depth + 1, full);
    }
  }

  visit(null, 0, '');
  // Safety catch for any orphaned folders
  for (final f in all) {
    if (visited.add(f.id)) {
      result.add((folder: f, depth: 0, pathLabel: f.name));
    }
  }
  return result;
}

Future<List<String>?> showAssignMediaFoldersDialog(
  BuildContext context, {
  required AppStrings strings,
  required String itemKey,
  required List<String> initialFolderIds,
}) async {
  List<MediaFolder> folders = await MediaLibraryService.instance.loadFolders();
  if (!context.mounted) return null;
  final selected = Set<String>.from(initialFolderIds);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final primary = AppBranding.headerColor(isDark: isDark);

  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final flat = flattenFolderTree(folders);
        return Directionality(
          textDirection: strings.textDirection,
          child: AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.folder_rounded, size: 22),
                const SizedBox(width: 8),
                Expanded(child: Text(strings.mediaAddToFolder)),
                IconButton(
                  tooltip: strings.mediaCreateFolder,
                  icon: const Icon(Icons.create_new_folder_rounded),
                  onPressed: () async {
                    final name = await showMediaRenameDialog(
                      ctx,
                      strings: strings,
                      title: strings.mediaCreateFolder,
                      currentName: '',
                    );
                    if (name == null) return;
                    final updated =
                        await MediaLibraryService.instance.createFolder(name);
                    final created = updated.where(
                      (f) => !folders.any((old) => old.id == f.id),
                    );
                    setLocal(() {
                      folders = updated;
                      for (final c in created) {
                        selected.add(c.id);
                      }
                    });
                  },
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360, minWidth: 270),
              child: flat.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                        strings.mediaNoFolders,
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: flat.length,
                      itemBuilder: (_, i) {
                        final entry = flat[i];
                        final checked = selected.contains(entry.folder.id);
                        return CheckboxListTile(
                          value: checked,
                          contentPadding: EdgeInsetsDirectional.only(
                            start: 4.0 + (entry.depth.clamp(0, 5) * 16.0),
                            end: 4.0,
                          ),
                          title: Text(
                            entry.folder.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: entry.depth > 0
                              ? Text(
                                  entry.pathLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11),
                                )
                              : null,
                          secondary: Icon(
                            entry.depth > 0
                                ? Icons.subdirectory_arrow_right_rounded
                                : Icons.folder_outlined,
                            color: checked ? primary : null,
                            size: 20,
                          ),
                          onChanged: (v) {
                            setLocal(() {
                              if (v == true) {
                                selected.add(entry.folder.id);
                              } else {
                                selected.remove(entry.folder.id);
                              }
                            });
                          },
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(strings.closeLabel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final list = selected.toList();
                  await MediaLibraryService.instance
                      .setItemFolders(itemKey, list);
                  if (ctx.mounted) Navigator.pop(ctx, list);
                },
                child: Text(strings.whiteboardDoneLabel),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Dialog allowing the user to move a folder to Top Level or any non-descendant folder.
Future<String?> showMoveFolderDialog(
  BuildContext context, {
  required AppStrings strings,
  required List<MediaFolder> allFolders,
  required MediaFolder folderToMove,
}) async {
  final blocked =
      MediaLibraryService.instance.descendantIds(allFolders, folderToMove.id);
  final flat = flattenFolderTree(allFolders)
      .where((e) => !blocked.contains(e.folder.id))
      .toList();

  return showDialog<String>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: strings.textDirection,
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.drive_file_move_rounded, size: 22),
            const SizedBox(width: 8),
            Expanded(child: Text(strings.anyFileMoveFolder)),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360, minWidth: 260),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.home_work_outlined),
                title: Text(strings.anyFileRootFolder),
                selected: folderToMove.parentId == null,
                onTap: () => Navigator.pop(ctx, '__ROOT__'),
              ),
              const Divider(height: 1),
              ...flat.map(
                (entry) => ListTile(
                  contentPadding: EdgeInsetsDirectional.only(
                    start: 16.0 + (entry.depth.clamp(0, 5) * 14.0),
                    end: 12.0,
                  ),
                  leading: const Icon(Icons.folder_outlined, size: 20),
                  title: Text(
                    entry.folder.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: folderToMove.parentId == entry.folder.id,
                  onTap: () => Navigator.pop(ctx, entry.folder.id),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.anyFileCancel),
          ),
        ],
      ),
    ),
  );
}

/// Mandatory save confirmation shown every time edits are saved inside AnyFile.
Future<SaveTargetMode> showSaveOriginalOrDuplicateDialog(
  BuildContext context, {
  required AppStrings strings,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final primary = AppBranding.headerColor(isDark: isDark);
  final mode = await showDialog<SaveTargetMode>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: strings.textDirection,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.save_rounded, color: primary, size: 22),
            const SizedBox(width: 8),
            Expanded(child: Text(strings.anyFileSaveTitle)),
          ],
        ),
        content: Text(strings.anyFileSaveQuestion),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, SaveTargetMode.cancel),
            child: Text(strings.anyFileCancel),
          ),
          if (!kIsWeb)
            OutlinedButton.icon(
              onPressed: () =>
                  Navigator.pop(ctx, SaveTargetMode.overwriteOriginal),
              icon: const Icon(Icons.edit_document, size: 17),
              label: Text(strings.anyFileOverwriteOriginal),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, SaveTargetMode.saveDuplicate),
            icon: const Icon(Icons.file_copy_rounded, size: 17),
            label: Text(strings.anyFileSaveDuplicate),
          ),
        ],
      ),
    ),
  );
  return mode ?? SaveTargetMode.cancel;
}

/// Saves edited bytes according to [mode] (`overwriteOriginal` vs `saveDuplicate`
/// into `Download/Ibadia`) and shows an accurate foreground notice.
Future<MediaSaveResult> saveEditedMediaBytes(
  BuildContext context, {
  required AppStrings strings,
  required MediaLibraryItem item,
  required Uint8List bytes,
  required SaveTargetMode mode,
  String? suggestedFileName,
}) async {
  if (mode == SaveTargetMode.cancel) return MediaSaveResult.failed;

  final baseName = suggestedFileName?.trim().isNotEmpty == true
      ? suggestedFileName!.trim()
      : item.name;
  final mime = item.mimeType.isNotEmpty
      ? item.mimeType
      : MediaFormatMeta.defaultMimeType(baseName, item.kind);

  if (kIsWeb) {
    try {
      final dot = baseName.lastIndexOf('.');
      final stem = dot > 0 ? baseName.substring(0, dot) : baseName;
      final ext = dot > 0 ? baseName.substring(dot + 1) : item.effectiveExtension;
      await FileSaver.instance.saveFile(
        name: '${stem}_edited',
        bytes: bytes,
        ext: ext.isNotEmpty ? ext : 'bin',
        mimeType: MimeType.other,
      );
      if (context.mounted) {
        showTopForegroundNotice(
          context,
          message: strings.anyFileWebSaveNote,
          textDirection: strings.textDirection,
          icon: Icons.download_done_rounded,
        );
      }
      return MediaSaveResult(saved: true, displayName: '${stem}_edited.$ext');
    } catch (_) {
      if (context.mounted) {
        showTopForegroundNotice(
          context,
          message: strings.anyFileSaveFailed,
          textDirection: strings.textDirection,
          icon: Icons.error_outline_rounded,
        );
      }
      return MediaSaveResult.failed;
    }
  }

  if (mode == SaveTargetMode.overwriteOriginal) {
    final ok = await MediaLibraryBridge.instance.overwriteOriginalFile(
      filePath: item.path,
      contentUri: item.contentUri,
      bytes: bytes,
    );
    if (ok) {
      if (context.mounted) {
        showTopForegroundNotice(
          context,
          message: strings.anyFileOverwrittenNotice,
          textDirection: strings.textDirection,
          icon: Icons.check_circle_rounded,
        );
      }
      return MediaSaveResult(
        saved: true,
        overwritten: true,
        path: item.path,
        displayName: item.name,
      );
    }

    // Read-only fallback → save duplicate in Download/Ibadia and inform honestly.
    final dup = await MediaLibraryBridge.instance.saveFileToIbadiaDownloads(
      bytes: bytes,
      fileName: _appendEditedSuffix(baseName),
      mimeType: mime,
    );
    if (context.mounted) {
      showTopForegroundNotice(
        context,
        message: dup.saved
            ? strings.anyFileReadOnlyFallback
            : strings.anyFileSaveFailed,
        textDirection: strings.textDirection,
        icon: dup.saved ? Icons.info_outline_rounded : Icons.error_outline_rounded,
      );
    }
    return MediaSaveResult(
      saved: dup.saved,
      fallbackDuplicate: dup.saved,
      path: dup.path,
      displayName: dup.displayName,
    );
  }

  // Save as Duplicate in Download/Ibadia
  final dup = await MediaLibraryBridge.instance.saveFileToIbadiaDownloads(
    bytes: bytes,
    fileName: _appendEditedSuffix(baseName),
    mimeType: mime,
  );
  if (context.mounted) {
    showTopForegroundNotice(
      context,
      message: dup.saved ? strings.anyFileSavedToIbadia : strings.anyFileSaveFailed,
      textDirection: strings.textDirection,
      icon: dup.saved ? Icons.download_done_rounded : Icons.error_outline_rounded,
    );
  }
  return dup;
}

String _appendEditedSuffix(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot > 0) {
    return '${fileName.substring(0, dot)}_edited${fileName.substring(dot)}';
  }
  return '${fileName}_edited';
}

/// Reads raw bytes for any [MediaLibraryItem] on Web or Android.
Future<Uint8List?> readMediaItemBytes(MediaLibraryItem item) async {
  if (item.webBytes != null && item.webBytes!.isNotEmpty) {
    return Uint8List.fromList(item.webBytes!);
  }
  return MediaLibraryBridge.instance.readFileBytes(
    filePath: item.path,
    contentUri: item.contentUri,
  );
}

Future<bool> confirmDiscardUnsavedChanges(
  BuildContext context, {
  required AppStrings strings,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: strings.textDirection,
      child: AlertDialog(
        title: Text(strings.anyFileUnsavedTitle),
        content: Text(strings.anyFileUnsavedBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.anyFileCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(strings.anyFileDiscardBtn),
          ),
        ],
      ),
    ),
  );
  return res == true;
}

Future<void> shareMediaItem(
  MediaLibraryItem item, {
  String? displayTitle,
}) async {
  final name = displayTitle?.trim().isNotEmpty == true
      ? displayTitle!.trim()
      : item.name;
  try {
    if (kIsWeb && item.webBytes != null && item.webBytes!.isNotEmpty) {
      await Share.shareXFiles(
        [
          XFile.fromData(
            Uint8List.fromList(item.webBytes!),
            name: item.name,
            mimeType: item.mimeType,
          ),
        ],
        subject: name,
      );
      return;
    }
    if (item.path.isNotEmpty) {
      await Share.shareXFiles(
        [XFile(item.path, name: item.name, mimeType: item.mimeType)],
        subject: name,
      );
      return;
    }
    await Share.share(name);
  } catch (_) {}
}

String _formatDateMs(int ms) {
  if (ms <= 0) return '—';
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$y-$m-$d  $hh:$mm';
}

/// Shows detailed metadata for a file inside AnyFile or any viewer/editor.
Future<void> showMediaInfoDialog(
  BuildContext context, {
  required AppStrings strings,
  required MediaLibraryItem item,
  required String displayTitle,
}) async {
  final ext = item.effectiveExtension.toUpperCase();
  final formatText = [
    if (ext.isNotEmpty) ext,
    if (item.mimeType.isNotEmpty) item.mimeType,
  ].join(' • ');

  Widget infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.grey,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              value.isNotEmpty ? value : '—',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: strings.textDirection,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(
              MediaFormatMeta.icon(item.kind),
              color: MediaFormatMeta.accent(item.kind),
              size: 22,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.anyFileInfoTitle,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              infoRow(strings.anyFileInfoName, displayTitle),
              infoRow(
                strings.anyFileInfoLocation,
                item.path.isNotEmpty ? item.folderLabel : item.contentUri,
              ),
              infoRow(strings.anyFileInfoFormat, formatText),
              infoRow(strings.anyFileInfoSize, item.formattedSize),
              infoRow(
                strings.anyFileInfoModified,
                _formatDateMs(item.dateModifiedMs),
              ),
              if (item.formattedDuration.isNotEmpty)
                infoRow(strings.anyFileInfoDuration, item.formattedDuration),
              if (item.path.isNotEmpty) ...[
                const Divider(height: 16),
                SelectableText(
                  item.path,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.closeLabel),
          ),
        ],
      ),
    ),
  );
}

/// Rename dialog that lets the user edit ONLY the base file name while keeping
/// the original extension (`.pdf`, `.mp4`, etc.) locked and non-editable.
Future<String?> showLockedExtensionRenameDialog(
  BuildContext context, {
  required AppStrings strings,
  required MediaLibraryItem item,
  required String currentDisplayName,
}) async {
  if (item.isWhiteboard) {
    return showMediaRenameDialog(
      context,
      strings: strings,
      title: strings.mediaRenameFile,
      currentName: currentDisplayName,
    );
  }
  final extWithDot = item.extensionWithDot;
  String initialStem = currentDisplayName;
  if (extWithDot.isNotEmpty &&
      initialStem.toLowerCase().endsWith(extWithDot.toLowerCase())) {
    initialStem =
        initialStem.substring(0, initialStem.length - extWithDot.length);
  }
  final ctrl = TextEditingController(text: initialStem);
  String? errorText;
  final illegal = RegExp(r'[\\/:*?"<>|]');

  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        void submit() {
          final stem = ctrl.text.trim();
          if (stem.isEmpty || illegal.hasMatch(stem)) {
            setLocal(() => errorText = strings.anyFileInvalidFileName);
            return;
          }
          Navigator.pop(ctx, '$stem$extWithDot');
        }

        return Directionality(
          textDirection: strings.textDirection,
          child: AlertDialog(
            title: Text(strings.mediaRenameFile),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ctrl,
                        autofocus: true,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) {
                          if (errorText != null) {
                            setLocal(() => errorText = null);
                          }
                        },
                        onSubmitted: (_) => submit(),
                        decoration: InputDecoration(
                          isDense: true,
                          errorText: errorText,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    if (extWithDot.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.grey.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          extWithDot,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (extWithDot.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 14,
                        color: Colors.grey,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          strings.anyFileExtensionLocked,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Colors.grey,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(strings.anyFileCancel),
              ),
              FilledButton(
                onPressed: submit,
                child: Text(strings.whiteboardDoneLabel),
              ),
            ],
          ),
        );
      },
    ),
  );
  ctrl.dispose();
  return res;
}

/// Shows a bottom sheet letting the user share any PDF either as:
/// - the original PDF file, OR
/// - high-quality lossless PNG image(s) (current/first page or all pages).
/// Works both inside [PdfReaderScreen] and outside in AnyFile hub.
Future<void> showPdfShareOptionsSheet(
  BuildContext context, {
  required AppStrings strings,
  required MediaLibraryItem item,
  required String displayTitle,
  int? currentPageIndex,
  String? openDocId,
  int? totalPageCount,
}) async {
  if (!item.isPdf) {
    await shareMediaItem(item, displayTitle: displayTitle);
    return;
  }

  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final bg = isDark ? const Color(0xFF141D19) : Colors.white;
      final iconColor = isDark ? Colors.white : const Color(0xFF111827);
      final singleLabel = currentPageIndex != null
          ? '${strings.pdfShareCurrentPagePng} (${currentPageIndex + 1})'
          : strings.pdfShareFirstPagePng;
      return Directionality(
        textDirection: strings.textDirection,
        child: Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(Icons.share_rounded, size: 20, color: iconColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          strings.pdfShareTitle,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.picture_as_pdf_rounded,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                    title: Text(
                      strings.pdfShareAsPdf,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onTap: () => Navigator.pop(ctx, 'pdf'),
                  ),
                  const SizedBox(height: 4),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(0xFF047857).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.image_rounded,
                        color: Color(0xFF047857),
                      ),
                    ),
                    title: Text(
                      strings.pdfShareAsPng,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      singleLabel,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onTap: () => Navigator.pop(ctx, 'png_single'),
                  ),
                  if (totalPageCount == null || totalPageCount > 1) ...[
                    const SizedBox(height: 4),
                    ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0284C7).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.collections_rounded,
                          color: Color(0xFF0284C7),
                        ),
                      ),
                      title: Text(
                        strings.pdfShareAllPagesPng,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        totalPageCount != null
                            ? '$totalPageCount PNG'
                            : 'High Quality PNG',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onTap: () => Navigator.pop(ctx, 'png_all'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  if (choice == null || !context.mounted) return;
  if (choice == 'pdf') {
    await shareMediaItem(item, displayTitle: displayTitle);
    return;
  }

  // Export High-Quality PNG(s) with a clean progress dialog
  bool dialogOpen = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => Directionality(
      textDirection: strings.textDirection,
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(strings.pdfShareConverting)),
          ],
        ),
      ),
    ),
  );

  void closeProgress() {
    if (dialogOpen && context.mounted) {
      dialogOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  try {
    final targetPage = currentPageIndex ?? 0;
    final stem = item.baseName.isNotEmpty ? item.baseName : 'page';

    if (kIsWeb) {
      String? docId = openDocId;
      bool openedHere = false;
      int pages = totalPageCount ?? 1;
      if (docId == null) {
        final bytes = item.webBytes != null
            ? Uint8List.fromList(item.webBytes!)
            : null;
        if (bytes == null || bytes.isEmpty) {
          closeProgress();
          if (context.mounted) {
            showTopForegroundNotice(
              context,
              message: strings.pdfShareFailed,
              textDirection: strings.textDirection,
              icon: Icons.error_outline_rounded,
            );
          }
          return;
        }
        final handle = await MediaLibraryBridge.instance.openPdfDocument(
          webBytes: bytes,
        );
        docId = handle.docId;
        pages = handle.pageCount;
        openedHere = true;
      }
      final indices = choice == 'png_all'
          ? List<int>.generate(pages > 20 ? 20 : pages, (i) => i)
          : [targetPage.clamp(0, pages > 0 ? pages - 1 : 0)];
      final xFiles = <XFile>[];
      for (final idx in indices) {
        final png = await MediaLibraryBridge.instance.renderPdfPagePng(
          docId,
          idx,
          widthPx: 2000,
        );
        if (png != null && png.isNotEmpty) {
          xFiles.add(
            XFile.fromData(
              png,
              name: '${stem}_p${idx + 1}.png',
              mimeType: 'image/png',
            ),
          );
        }
      }
      if (openedHere) {
        await MediaLibraryBridge.instance.closePdfDocument(docId);
      }
      closeProgress();
      if (xFiles.isNotEmpty) {
        await Share.shareXFiles(xFiles, subject: displayTitle);
      } else if (context.mounted) {
        showTopForegroundNotice(
          context,
          message: strings.pdfShareFailed,
          textDirection: strings.textDirection,
          icon: Icons.error_outline_rounded,
        );
      }
      return;
    }

    // Android native high-res lossless PNG file rendering (fast, zero IPC bloat)
    final pageIndices = choice == 'png_all' ? null : <int>[targetPage];
    final paths = await MediaLibraryBridge.instance.renderPdfPagesToPngFiles(
      filePath: item.path.isNotEmpty ? item.path : null,
      contentUri: item.contentUri.isNotEmpty ? item.contentUri : null,
      pageIndices: pageIndices,
      widthPx: 2200,
      baseName: stem,
    );
    closeProgress();
    if (paths.isEmpty) {
      if (context.mounted) {
        showTopForegroundNotice(
          context,
          message: strings.pdfShareFailed,
          textDirection: strings.textDirection,
          icon: Icons.error_outline_rounded,
        );
      }
      return;
    }
    await Share.shareXFiles(
      paths.map((p) => XFile(p, mimeType: 'image/png')).toList(),
      subject: displayTitle,
    );
  } catch (_) {
    closeProgress();
    if (context.mounted) {
      showTopForegroundNotice(
        context,
        message: strings.pdfShareFailed,
        textDirection: strings.textDirection,
        icon: Icons.error_outline_rounded,
      );
    }
  }
}
