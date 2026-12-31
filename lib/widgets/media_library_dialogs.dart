import 'dart:convert';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../core/config/app_branding.dart';
import '../core/config/app_flavor.dart';
import '../core/config/ibadia_folders.dart';
import '../core/l10n/app_strings.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import 'standalone_apps_sheet.dart';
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
/// When [allowAppOnly] is true (PDF drawings/layers), displays 3 choices with
/// **Save in App Only** highlighted first as the primary default.
Future<SaveTargetMode> showSaveOriginalOrDuplicateDialog(
  BuildContext context, {
  required AppStrings strings,
  bool allowAppOnly = false,
  String? complexWarning,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final primary = AppBranding.headerColor(isDark: isDark);
  final warningBox = (complexWarning != null && complexWarning.trim().isNotEmpty)
      ? Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.2 : 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: const Color(0xFFD97706).withValues(alpha: 0.45),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  complexWarning,
                  style: TextStyle(
                    fontSize: 11.8,
                    height: 1.35,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        )
      : null;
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
        content: allowAppOnly
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (warningBox != null) warningBox,
                  Text(strings.anyFileSaveQuestion),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    onPressed: () =>
                        Navigator.pop(ctx, SaveTargetMode.appOnly),
                    icon: const Icon(Icons.layers_rounded, size: 18),
                    label: Text(
                      strings.anyFileSaveAppOnly,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      strings.anyFileSaveAppOnlyDesc,
                      style: TextStyle(
                        fontSize: 11.2,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (!kIsWeb) ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () =>
                          Navigator.pop(ctx, SaveTargetMode.overwriteOriginal),
                      icon: const Icon(Icons.edit_document, size: 17),
                      label: Text(strings.anyFileOverwriteOriginal),
                    ),
                    const SizedBox(height: 8),
                  ],
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    onPressed: () =>
                        Navigator.pop(ctx, SaveTargetMode.saveDuplicate),
                    icon: const Icon(Icons.file_copy_rounded, size: 17),
                    label: Text(strings.anyFileSaveDuplicate),
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (warningBox != null) warningBox,
                  Text(strings.anyFileSaveQuestion),
                ],
              ),
        actions: allowAppOnly
            ? [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, SaveTargetMode.cancel),
                  child: Text(strings.anyFileCancel),
                ),
              ]
            : [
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
                  onPressed: () =>
                      Navigator.pop(ctx, SaveTargetMode.saveDuplicate),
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
      subfolder: IbadiaFolders.anyfile,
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
    subfolder: IbadiaFolders.anyfile,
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

/// Immediately stars an unstarred item; asks for confirmation before unstarring.
/// Returns `null` if the user cancels the unstar confirmation dialog.
Future<MediaItemMeta?> confirmUnstarAndToggle(
  BuildContext context, {
  required AppStrings strings,
  required String itemKey,
  required bool currentlyStarred,
}) async {
  if (currentlyStarred) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: strings.textDirection,
        child: AlertDialog(
          title: Text(strings.unstarConfirmTitle),
          content: Text(strings.unstarConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(strings.keepStarredBtn),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(strings.unstarBtn),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return null;
  }
  return MediaLibraryService.instance.toggleStar(itemKey);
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
/// - **PDF** (full original file OR custom selected pages like `1`, `2-5`, `1, 3, 7`), OR
/// - **High-Quality PNG** images for those exact selected pages.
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

  final ctrl = TextEditingController();
  final actionResult = await showModalBottomSheet<({String mode, String raw})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final bg = isDark ? const Color(0xFF141D19) : Colors.white;
          final iconColor = isDark ? Colors.white : const Color(0xFF111827);
          final parsed = parsePdfPageSelection(
            ctrl.text,
            totalPages: totalPageCount,
          );
          final isBlank = ctrl.text.trim().isEmpty;
          final canShare = isBlank || parsed.isValid;

          String helperText;
          Color helperColor;
          if (!parsed.isValid) {
            helperText = parsed.isOutOfRange && totalPageCount != null
                ? strings.pdfSharePagesOutOfRange(totalPageCount)
                : strings.pdfShareInvalidRange;
            helperColor = const Color(0xFFDC2626);
          } else if (isBlank) {
            helperText = totalPageCount != null
                ? '${strings.pdfShareAllChip} ($totalPageCount)'
                : strings.pdfShareAllChip;
            helperColor = const Color(0xFF047857);
          } else {
            helperText = strings.pdfShareSelectedCount(parsed.indices.length);
            helperColor = const Color(0xFF047857);
          }

          return Directionality(
            textDirection: strings.textDirection,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(22)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.grey.withValues(alpha: 0.4),
                              borderRadius: BorderRadius.circular(2),
                            ),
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
                            if (totalPageCount != null && totalPageCount > 0)
                              Text(
                                '$totalPageCount ${strings.pdfLblPages}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Custom page range input (`1`, `2-5`, `1, 3, 7`)
                        Text(
                          strings.pdfSharePagesLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: ctrl,
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.done,
                          onChanged: (_) => setSheetState(() {}),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: strings.pdfSharePagesHint,
                            prefixIcon: const Icon(
                              Icons.filter_list_rounded,
                              size: 18,
                            ),
                            suffixIcon: ctrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    onPressed: () {
                                      ctrl.clear();
                                      setSheetState(() {});
                                    },
                                  )
                                : null,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                strings.pdfShareAllChip,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () {
                                ctrl.clear();
                                setSheetState(() {});
                              },
                            ),
                            if (currentPageIndex != null) ...[
                              const SizedBox(width: 6),
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  '${strings.pdfShareCurrentChip} (${currentPageIndex + 1})',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                onPressed: () {
                                  ctrl.text = '${currentPageIndex + 1}';
                                  setSheetState(() {});
                                },
                              ),
                            ],
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                helperText,
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: helperColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ListTile(
                          enabled: canShare,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626)
                                  .withValues(alpha: canShare ? 0.14 : 0.06),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.picture_as_pdf_rounded,
                              color: canShare
                                  ? const Color(0xFFDC2626)
                                  : Colors.grey,
                            ),
                          ),
                          title: Text(
                            strings.pdfShareAsPdf,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            isBlank ? item.name : helperText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onTap: canShare
                              ? () => Navigator.pop(
                                    ctx,
                                    (mode: 'pdf', raw: ctrl.text.trim()),
                                  )
                              : null,
                        ),
                        const SizedBox(height: 4),
                        ListTile(
                          enabled: canShare,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: const Color(0xFF047857)
                                  .withValues(alpha: canShare ? 0.14 : 0.06),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.image_rounded,
                              color: canShare
                                  ? const Color(0xFF047857)
                                  : Colors.grey,
                            ),
                          ),
                          title: Text(
                            strings.pdfShareAsPng,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            isBlank ? strings.pdfShareAllPagesPng : helperText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onTap: canShare
                              ? () => Navigator.pop(
                                    ctx,
                                    (mode: 'png', raw: ctrl.text.trim()),
                                  )
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
  ctrl.dispose();

  if (actionResult == null || !context.mounted) return;
  final mode = actionResult.mode;
  final rawRange = actionResult.raw;
  final isAllPages = rawRange.isEmpty;

  // Fast path: full original PDF with no custom range
  if (mode == 'pdf' && isAllPages) {
    await shareMediaItem(item, displayTitle: displayTitle);
    return;
  }

  final parsed = parsePdfPageSelection(rawRange, totalPages: totalPageCount);
  if (!isAllPages && !parsed.isValid) {
    showTopForegroundNotice(
      context,
      message: parsed.isOutOfRange && totalPageCount != null
          ? strings.pdfSharePagesOutOfRange(totalPageCount)
          : strings.pdfShareInvalidRange,
      textDirection: strings.textDirection,
      icon: Icons.error_outline_rounded,
    );
    return;
  }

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
            Expanded(
              child: Text(
                mode == 'pdf'
                    ? strings.pdfShareExportingPdf
                    : strings.pdfShareConverting,
              ),
            ),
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
    final stem = item.baseName.isNotEmpty ? item.baseName : 'document';

    if (kIsWeb) {
      String? docId = openDocId;
      bool openedHere = false;
      int pages = totalPageCount ?? 0;
      if (docId == null) {
        final bytes = item.webBytes != null
            ? Uint8List.fromList(item.webBytes!)
            : null;
        if (bytes == null || bytes.isEmpty) {
          closeProgress();
          if (context.mounted) {
            showTopForegroundNotice(
              context,
              message: mode == 'pdf'
                  ? strings.pdfSharePdfFailed
                  : strings.pdfShareFailed,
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

      final webParsed = parsePdfPageSelection(rawRange, totalPages: pages);
      if (!webParsed.isValid || webParsed.indices.isEmpty) {
        if (openedHere) {
          await MediaLibraryBridge.instance.closePdfDocument(docId);
        }
        closeProgress();
        if (context.mounted) {
          showTopForegroundNotice(
            context,
            message: webParsed.isOutOfRange
                ? strings.pdfSharePagesOutOfRange(pages)
                : strings.pdfShareInvalidRange,
            textDirection: strings.textDirection,
            icon: Icons.error_outline_rounded,
          );
        }
        return;
      }

      final targetIndices = webParsed.indices.take(30).toList();
      if (mode == 'pdf') {
        final outPdf = pw.Document();
        for (final idx in targetIndices) {
          final png = await MediaLibraryBridge.instance.renderPdfPagePng(
            docId,
            idx,
            widthPx: 1800,
          );
          if (png == null || png.isEmpty) continue;
          final sz = await MediaLibraryBridge.instance.getPdfPageSize(docId, idx);
          final img = pw.MemoryImage(png);
          outPdf.addPage(
            pw.Page(
              pageFormat: PdfPageFormat(sz.width, sz.height),
              margin: pw.EdgeInsets.zero,
              build: (_) => pw.Image(img, fit: pw.BoxFit.contain),
            ),
          );
        }
        if (openedHere) {
          await MediaLibraryBridge.instance.closePdfDocument(docId);
        }
        final outBytes = await outPdf.save();
        closeProgress();
        await Share.shareXFiles(
          [
            XFile.fromData(
              outBytes,
              name: '${stem}_pages.pdf',
              mimeType: 'application/pdf',
            ),
          ],
          subject: displayTitle,
        );
        return;
      }

      final xFiles = <XFile>[];
      for (final idx in targetIndices) {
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

    // Android native custom PDF or high-quality lossless PNG export
    final pageIndices = isAllPages ? null : parsed.indices;
    if (mode == 'pdf') {
      final outPath = await MediaLibraryBridge.instance.exportPdfPagesToFile(
        filePath: item.path.isNotEmpty ? item.path : null,
        contentUri: item.contentUri.isNotEmpty ? item.contentUri : null,
        pageIndices: pageIndices,
        includeEdits: false,
        baseName: '${stem}_pages',
      );
      closeProgress();
      if (outPath == null || outPath.isEmpty) {
        if (context.mounted) {
          showTopForegroundNotice(
            context,
            message: strings.pdfSharePdfFailed,
            textDirection: strings.textDirection,
            icon: Icons.error_outline_rounded,
          );
        }
        return;
      }
      await Share.shareXFiles(
        [XFile(outPath, mimeType: 'application/pdf')],
        subject: displayTitle,
      );
      return;
    }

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
        message:
            mode == 'pdf' ? strings.pdfSharePdfFailed : strings.pdfShareFailed,
        textDirection: strings.textDirection,
        icon: Icons.error_outline_rounded,
      );
    }
  }
}

/// Launches the PDF Print workflow from either [PdfReaderScreen] or AnyFile hub 3-dot menu.
/// If saved drawings or active hidden masks exist, prompts the user to choose between
/// **Original PDF** and **With Edits & Masks**.
Future<void> showPdfPrintFlow(
  BuildContext context, {
  required AppStrings strings,
  required MediaLibraryItem item,
  required String displayTitle,
  Map<int, List<PdfPageStroke>>? strokesByPage,
  Map<int, List<PdfMaskItem>>? masksByPage,
}) async {
  if (!item.isPdf) return;

  final Map<int, List<PdfPageStroke>> strokes = strokesByPage ??
      (await MediaLibraryService.instance.loadInkDraft(item.stableKey) ??
          await MediaLibraryService.instance.loadDocumentStrokes(item.stableKey));
  final Map<int, List<PdfMaskItem>> masks = masksByPage ??
      await MediaLibraryService.instance.loadDocumentMasks(item.stableKey);

  final hasVisibleInk = strokes.values.any(
    (list) => list.any((s) => !s.hidden && s.points.isNotEmpty),
  );
  final hasActiveMasks = masks.values.any(
    (list) => list.any((m) => !m.revealed),
  );
  final hasEditsOrMasks = hasVisibleInk || hasActiveMasks;

  bool includeEdits = false;
  if (hasEditsOrMasks) {
    if (!context.mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: strings.textDirection,
        child: AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.print_rounded, size: 22),
              const SizedBox(width: 8),
              Expanded(child: Text(strings.pdfPrintDialogTitle)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(
                  Icons.picture_as_pdf_rounded,
                  color: Color(0xFF047857),
                ),
                title: Text(
                  strings.pdfPrintOriginal,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  strings.pdfPrintOriginalSub,
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () => Navigator.pop(ctx, 'original'),
              ),
              const SizedBox(height: 6),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(
                  Icons.layers_rounded,
                  color: Color(0xFF0284C7),
                ),
                title: Text(
                  strings.pdfPrintWithEdits,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  strings.pdfPrintWithEditsSub,
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () => Navigator.pop(ctx, 'edited'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(strings.pdfClearConfirmCancel),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    includeEdits = choice == 'edited';
  }

  bool dialogOpen = false;
  if (includeEdits && !kIsWeb && context.mounted) {
    dialogOpen = true;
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
              Expanded(child: Text(strings.pdfPrintPreparing)),
            ],
          ),
        ),
      ),
    );
  }

  void closeProgress() {
    if (dialogOpen && context.mounted) {
      dialogOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  try {
    final encodedStrokes = <String, dynamic>{};
    if (includeEdits) {
      strokes.forEach((pageIdx, list) {
        final visible = list
            .where((s) => !s.hidden && s.points.isNotEmpty)
            .map((s) => s.toNativeJson())
            .toList();
        if (visible.isNotEmpty) {
          encodedStrokes['$pageIdx'] = visible;
        }
      });
    }
    final encodedMasks = <String, dynamic>{};
    if (includeEdits) {
      masks.forEach((pageIdx, list) {
        final hidden = list
            .where((m) => !m.revealed)
            .map((m) => m.toNativeJson())
            .toList();
        if (hidden.isNotEmpty) {
          encodedMasks['$pageIdx'] = hidden;
        }
      });
    }

    final ok = await MediaLibraryBridge.instance.printPdfDocument(
      filePath: item.path.isNotEmpty ? item.path : null,
      contentUri: item.contentUri.isNotEmpty ? item.contentUri : null,
      webBytes: item.webBytes != null ? Uint8List.fromList(item.webBytes!) : null,
      jobName: displayTitle,
      strokesByPageJson: jsonEncode(encodedStrokes),
      masksByPageJson: jsonEncode(encodedMasks),
      includeEdits: includeEdits,
    );
    closeProgress();
    if (!ok && context.mounted) {
      showTopForegroundNotice(
        context,
        message: strings.pdfPrintFailed,
        textDirection: strings.textDirection,
        icon: Icons.error_outline_rounded,
      );
    }
  } catch (_) {
    closeProgress();
    if (context.mounted) {
      showTopForegroundNotice(
        context,
        message: strings.pdfPrintFailed,
        textDirection: strings.textDirection,
        icon: Icons.error_outline_rounded,
      );
    }
  }
}

/// Shares multiple selected files together in a single native Share sheet.
Future<void> shareMultipleMediaItems(List<MediaLibraryItem> items) async {
  if (items.isEmpty) return;
  final xFiles = <XFile>[];
  for (final item in items) {
    if (kIsWeb && item.webBytes != null && item.webBytes!.isNotEmpty) {
      xFiles.add(
        XFile.fromData(
          Uint8List.fromList(item.webBytes!),
          name: item.name,
          mimeType: item.mimeType,
        ),
      );
    } else if (item.path.isNotEmpty) {
      xFiles.add(XFile(item.path, name: item.name, mimeType: item.mimeType));
    }
  }
  if (xFiles.isEmpty) return;
  try {
    await Share.shareXFiles(xFiles);
  } catch (_) {}
}

String _safePdfOutputName(String rawName, String suffix) {
  var base = rawName.trim();
  if (base.toLowerCase().endsWith('.pdf')) {
    base = base.substring(0, base.length - 4);
  }
  base = base.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  if (base.isEmpty) base = 'document';
  return '${base}_$suffix.pdf';
}

/// Locks an unlocked PDF with a user password, asking Overwrite vs Save New Copy.
Future<bool> showPdfLockFlow(
  BuildContext context, {
  required AppStrings strings,
  required MediaLibraryItem item,
  required String displayTitle,
}) async {
  if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
    await launchFullAnyFileStudio(
      context,
      textDirection: strings.textDirection,
      featureLabel: 'PDF Lock',
    );
    return false;
  }
  if (!MediaLibraryBridge.instance.isPdfSecuritySupported) {
    showTopForegroundNotice(
      context,
      message: strings.pdfSecurityWebOnlyNotice,
      textDirection: strings.textDirection,
      icon: Icons.info_outline_rounded,
    );
    return false;
  }

  final passCtrl = TextEditingController();
  final confirmCtrl = TextEditingController();
  bool obscure = true;
  String? errorText;

  final chosenPassword = await showDialog<String>(
    context: context,
    builder: (dCtx) {
      return StatefulBuilder(
        builder: (dCtx, setLocal) {
          return Directionality(
            textDirection: strings.textDirection,
            child: AlertDialog(
              title: Row(
                children: [
                  const Icon(Icons.lock_rounded, color: Color(0xFF047857)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.pdfLockDialogTitle,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: passCtrl,
                    obscureText: obscure,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: strings.pdfPasswordHint,
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscure
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded,
                        ),
                        onPressed: () => setLocal(() => obscure = !obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: confirmCtrl,
                    obscureText: obscure,
                    decoration: InputDecoration(
                      labelText: strings.pdfPasswordConfirmHint,
                      errorText: errorText,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dCtx),
                  child: Text(strings.pdfClearConfirmCancel),
                ),
                FilledButton.icon(
                  onPressed: () {
                    final p1 = passCtrl.text;
                    final p2 = confirmCtrl.text;
                    if (p1.isEmpty) {
                      setLocal(() => errorText = strings.pdfPasswordEmpty);
                      return;
                    }
                    if (p1 != p2) {
                      setLocal(() => errorText = strings.pdfPasswordMismatch);
                      return;
                    }
                    Navigator.pop(dCtx, p1);
                  },
                  icon: const Icon(Icons.lock_rounded, size: 16),
                  label: Text(strings.pdfLockAction),
                ),
              ],
            ),
          );
        },
      );
    },
  );
  passCtrl.dispose();
  confirmCtrl.dispose();

  if (chosenPassword == null || chosenPassword.isEmpty || !context.mounted) {
    return false;
  }

  final mode = await showSaveOriginalOrDuplicateDialog(
    context,
    strings: strings,
  );
  if (mode == SaveTargetMode.cancel || !context.mounted) return false;

  final outMode = mode == SaveTargetMode.overwriteOriginal ? 'overwrite' : 'duplicate';
  final outName = _safePdfOutputName(displayTitle, 'locked');

  bool progressOpen = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (pCtx) => Directionality(
      textDirection: strings.textDirection,
      child: AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(strokeWidth: 2.5),
            const SizedBox(width: 16),
            Expanded(child: Text(strings.pdfSecurityProcessing)),
          ],
        ),
      ),
    ),
  ).then((_) => progressOpen = false);

  final res = await MediaLibraryBridge.instance.lockPdfDocument(
    filePath: item.path.isNotEmpty ? item.path : null,
    contentUri: item.contentUri.isNotEmpty ? item.contentUri : null,
    password: chosenPassword,
    outputMode: outMode,
    fileName: outName,
  );

  if (progressOpen && context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
  }
  if (!context.mounted) return false;

  final saved = (res['saved'] as bool?) ?? false;
  final errCode = (res['errorCode'] as String?) ?? '';
  if (saved) {
    showTopForegroundNotice(
      context,
      message: strings.pdfLockedSavedNotice,
      textDirection: strings.textDirection,
      icon: Icons.lock_rounded,
    );
    return true;
  }
  showTopForegroundNotice(
    context,
    message: errCode == 'PDF_ALREADY_LOCKED'
        ? strings.pdfAlreadyLockedNotice
        : strings.pdfSecurityFailed,
    textDirection: strings.textDirection,
    icon: Icons.error_outline_rounded,
  );
  return false;
}

/// Removes the password from an encrypted PDF after verifying it, asking Overwrite vs Save New Copy.
Future<bool> showPdfRemovePasswordFlow(
  BuildContext context, {
  required AppStrings strings,
  required MediaLibraryItem item,
  required String displayTitle,
  String? knownPassword,
}) async {
  if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
    await launchFullAnyFileStudio(
      context,
      textDirection: strings.textDirection,
      featureLabel: 'PDF Unlock',
    );
    return false;
  }
  if (!MediaLibraryBridge.instance.isPdfSecuritySupported) {
    showTopForegroundNotice(
      context,
      message: strings.pdfSecurityWebOnlyNotice,
      textDirection: strings.textDirection,
      icon: Icons.info_outline_rounded,
    );
    return false;
  }

  String? currentPassword = knownPassword;
  if (currentPassword == null || currentPassword.isEmpty) {
    final passCtrl = TextEditingController();
    bool obscure = true;
    String? errorText;
    currentPassword = await showDialog<String>(
      context: context,
      builder: (dCtx) {
        return StatefulBuilder(
          builder: (dCtx, setLocal) {
            return Directionality(
              textDirection: strings.textDirection,
              child: AlertDialog(
                title: Row(
                  children: [
                    const Icon(Icons.lock_open_rounded, color: Color(0xFF047857)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.pdfRemovePasswordDialogTitle,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ],
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.pdfRemovePasswordBody,
                      style: const TextStyle(fontSize: 12.8),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: passCtrl,
                      obscureText: obscure,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: strings.pdfPasswordHint,
                        errorText: errorText,
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscure
                                ? Icons.visibility_rounded
                                : Icons.visibility_off_rounded,
                          ),
                          onPressed: () => setLocal(() => obscure = !obscure),
                        ),
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dCtx),
                    child: Text(strings.pdfClearConfirmCancel),
                  ),
                  FilledButton.icon(
                    onPressed: () {
                      if (passCtrl.text.isEmpty) {
                        setLocal(() => errorText = strings.pdfPasswordEmpty);
                        return;
                      }
                      Navigator.pop(dCtx, passCtrl.text);
                    },
                    icon: const Icon(Icons.lock_open_rounded, size: 16),
                    label: Text(strings.pdfRemovePasswordAction),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    passCtrl.dispose();
  }

  if (currentPassword == null || currentPassword.isEmpty || !context.mounted) {
    return false;
  }

  final mode = await showSaveOriginalOrDuplicateDialog(
    context,
    strings: strings,
  );
  if (mode == SaveTargetMode.cancel || !context.mounted) return false;

  final outMode = mode == SaveTargetMode.overwriteOriginal ? 'overwrite' : 'duplicate';
  final outName = _safePdfOutputName(displayTitle, 'unlocked');

  bool progressOpen = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (pCtx) => Directionality(
      textDirection: strings.textDirection,
      child: AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(strokeWidth: 2.5),
            const SizedBox(width: 16),
            Expanded(child: Text(strings.pdfSecurityProcessing)),
          ],
        ),
      ),
    ),
  ).then((_) => progressOpen = false);

  final res = await MediaLibraryBridge.instance.removePdfPassword(
    filePath: item.path.isNotEmpty ? item.path : null,
    contentUri: item.contentUri.isNotEmpty ? item.contentUri : null,
    currentPassword: currentPassword,
    outputMode: outMode,
    fileName: outName,
  );

  if (progressOpen && context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
  }
  if (!context.mounted) return false;

  final saved = (res['saved'] as bool?) ?? false;
  final errCode = (res['errorCode'] as String?) ?? '';
  if (saved) {
    showTopForegroundNotice(
      context,
      message: strings.pdfUnlockedSavedNotice,
      textDirection: strings.textDirection,
      icon: Icons.lock_open_rounded,
    );
    return true;
  }
  showTopForegroundNotice(
    context,
    message: errCode == 'PDF_INVALID_PASSWORD'
        ? strings.pdfPasswordIncorrect
        : strings.pdfSecurityFailed,
    textDirection: strings.textDirection,
    icon: Icons.error_outline_rounded,
  );
  return false;
}

