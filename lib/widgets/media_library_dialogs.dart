import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';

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
      builder: (ctx, setLocal) => Directionality(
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
            constraints: const BoxConstraints(maxHeight: 340, minWidth: 260),
            child: folders.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      strings.mediaNoFolders,
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: folders.length,
                    itemBuilder: (_, i) {
                      final f = folders[i];
                      final checked = selected.contains(f.id);
                      return CheckboxListTile(
                        value: checked,
                        title: Text(f.name),
                        secondary: Icon(
                          Icons.folder_outlined,
                          color: checked ? primary : null,
                        ),
                        onChanged: (v) {
                          setLocal(() {
                            if (v == true) {
                              selected.add(f.id);
                            } else {
                              selected.remove(f.id);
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
                await MediaLibraryService.instance.setItemFolders(itemKey, list);
                if (ctx.mounted) Navigator.pop(ctx, list);
              },
              child: Text(strings.whiteboardDoneLabel),
            ),
          ],
        ),
      ),
    ),
  );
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
            item.webBytes!,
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
