import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../core/config/app_branding.dart';
import '../core/config/app_flavor.dart';
import '../providers/quran_providers.dart';
import '../services/android_updater_bridge.dart';
import '../services/suite_links_bridge.dart';
import '../services/web_platform_bridge.dart';
import 'web_pwa_widgets.dart';

class _FlavorReleaseEntry {
  final String version;
  final int buildNumber;
  final double? apkSizeMb;
  final String? apkUrl;
  final String? webUrl;

  const _FlavorReleaseEntry({
    required this.version,
    required this.buildNumber,
    this.apkSizeMb,
    this.apkUrl,
    this.webUrl,
  });

  factory _FlavorReleaseEntry.fromJson(Map<String, dynamic> json) {
    final sizeBytes = json['apkSizeBytes'];
    final sizeMb = json['apkSizeMb'];
    double? resolvedMb;
    if (sizeMb is num) {
      resolvedMb = sizeMb.toDouble();
    } else if (sizeBytes is num && sizeBytes > 0) {
      resolvedMb = sizeBytes.toDouble() / (1024 * 1024);
    }
    return _FlavorReleaseEntry(
      version: (json['version'] ?? AppBranding.appVersion).toString(),
      buildNumber: (json['buildNumber'] as num?)?.toInt() ?? 0,
      apkSizeMb: resolvedMb,
      apkUrl: json['apkUrl']?.toString(),
      webUrl: json['webUrl']?.toString(),
    );
  }
}

enum _FlavorDownloadStatus {
  idle,
  downloading,
  installing,
  readyToInstall,
  permissionRequired,
  error,
}

class _FlavorDownloadState {
  final _FlavorDownloadStatus status;
  final double? progress;
  final int receivedBytes;
  final int totalBytes;
  final String? filePath;
  final String? errorText;

  const _FlavorDownloadState({
    this.status = _FlavorDownloadStatus.idle,
    this.progress,
    this.receivedBytes = 0,
    this.totalBytes = -1,
    this.filePath,
    this.errorText,
  });

  bool get isBusy =>
      status == _FlavorDownloadStatus.downloading ||
      status == _FlavorDownloadStatus.installing;

  _FlavorDownloadState copyWith({
    _FlavorDownloadStatus? status,
    double? progress,
    bool clearProgress = false,
    int? receivedBytes,
    int? totalBytes,
    String? filePath,
    bool clearFilePath = false,
    String? errorText,
    bool clearErrorText = false,
  }) {
    return _FlavorDownloadState(
      status: status ?? this.status,
      progress: clearProgress ? null : (progress ?? this.progress),
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      filePath: clearFilePath ? null : (filePath ?? this.filePath),
      errorText: clearErrorText ? null : (errorText ?? this.errorText),
    );
  }
}

String _formatBytesMb(int bytes) {
  final mb = bytes / (1024.0 * 1024.0);
  return mb.toStringAsFixed(1);
}

/// Reusable AppBar icon button opening the Ibadia App Suite switcher from ANY
/// screen header across all 6 apps.
class AppSuiteHeaderButton extends StatelessWidget {
  final bool compact;

  const AppSuiteHeaderButton({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Ibadia App Suite',
      visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
      icon: Icon(
        Icons.apps_rounded,
        color: Colors.white,
        size: compact ? 21 : 23,
      ),
      onPressed: () => showStandaloneAppsSheet(context),
    );
  }
}

/// Fetches the unified `versions.json` catalog when reachable so the UI can
/// display real APK sizes and latest download links.
Future<Map<String, _FlavorReleaseEntry>> _fetchFlavorCatalog() async {
  for (final rawUrl in AppFlavorConfig.catalogManifestCandidateUrls) {
    try {
      final uri = Uri.parse(rawUrl);
      final resp = await http.get(uri).timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) continue;
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) continue;
      final apps = decoded['apps'];
      if (apps is! Map<String, dynamic>) continue;
      final out = <String, _FlavorReleaseEntry>{};
      apps.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          out[key] = _FlavorReleaseEntry.fromJson(value);
        }
      });
      if (out.isNotEmpty) return out;
    } catch (_) {
      // Try next mirror URL
    }
  }
  return const {};
}

Future<void> showStandaloneAppsSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => const DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: _buildSheetBody,
    ),
  );
}

Widget _buildSheetBody(BuildContext context, ScrollController scrollCtrl) {
  return _StandaloneAppsSheetContent(scrollController: scrollCtrl);
}

/// Settings card inviting users to install lightweight standalone Ibadia apps.
class StandaloneAppsCard extends ConsumerWidget {
  final Color cardBg;
  final Color cardBorder;

  const StandaloneAppsCard({
    super.key,
    required this.cardBg,
    required this.cardBorder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final current = AppFlavorConfig.currentSpec;
    final bool isStandaloneFlavor = !current.isFullSuite;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.apps_rounded, color: cs.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Ibadia App Suite',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: cs.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isStandaloneFlavor
                ? 'You are using ${current.displayName}. Switch to the full Ibadia suite or open/install other lightweight modules.'
                : 'Install smaller standalone apps for Quran, Tajweed, AnyFile, Whiteboard, or Arabi-Malayalam — web apps share your saved data automatically.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => showStandaloneAppsSheet(context),
            icon: const Icon(Icons.apps_rounded, size: 18),
            label: const Text('Browse All 6 Apps (Open / Web / APK)'),
            style: FilledButton.styleFrom(
              backgroundColor: AppBranding.headerEmerald,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StandaloneAppsSheetContent extends ConsumerStatefulWidget {
  final ScrollController scrollController;

  const _StandaloneAppsSheetContent({required this.scrollController});

  @override
  ConsumerState<_StandaloneAppsSheetContent> createState() =>
      _StandaloneAppsSheetContentState();
}

class _StandaloneAppsSheetContentState
    extends ConsumerState<_StandaloneAppsSheetContent>
    with WidgetsBindingObserver {
  Map<String, _FlavorReleaseEntry> _catalog = const {};
  final Set<String> _installedIds = <String>{};
  final Map<String, _FlavorDownloadState> _downloads =
      <String, _FlavorDownloadState>{};
  final Map<String, ApkDownloadCancelToken> _cancelTokens =
      <String, ApkDownloadCancelToken>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final token in _cancelTokens.values) {
      token.cancel();
    }
    _cancelTokens.clear();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        SuiteLinksBridge.instance.isNativeAndroid) {
      _refreshInstalledOnly();
    }
  }

  Future<void> _refreshInstalledOnly() async {
    final installed = <String>{};
    for (final spec in AppFlavorConfig.all) {
      if (spec.flavor == AppFlavorConfig.active) continue;
      final ok = await SuiteLinksBridge.instance
          .isAppInstalled(spec.androidPackageId);
      if (ok) installed.add(spec.id);
    }
    if (!mounted) return;
    setState(() {
      _installedIds
        ..clear()
        ..addAll(installed);
    });
  }

  Future<void> _load() async {
    final catalogFuture = _fetchFlavorCatalog();
    final installed = <String>{};
    if (SuiteLinksBridge.instance.isNativeAndroid) {
      for (final spec in AppFlavorConfig.all) {
        if (spec.flavor == AppFlavorConfig.active) continue;
        final ok = await SuiteLinksBridge.instance
            .isAppInstalled(spec.androidPackageId);
        if (ok) installed.add(spec.id);
      }
    }
    final data = await catalogFuture;
    if (!mounted) return;
    setState(() {
      _catalog = data;
      _installedIds
        ..clear()
        ..addAll(installed);
      _loading = false;
    });
  }

  Future<void> _openUrl(String url, String label) async {
    final t = ref.read(stringsProvider);
    final opened = kIsWeb
        ? WebPlatformBridge.instance.openExternalUrl(url)
        : await AndroidUpdaterBridge.instance.openExternalUrl(url);
    if (!opened && mounted) {
      showTopForegroundNotice(
        context,
        message: 'Could not open $label: $url',
        textDirection: t.textDirection,
        isError: true,
      );
    }
  }

  Future<void> _openSmart(AppFlavorSpec spec) async {
    final t = ref.read(stringsProvider);
    final res = await SuiteLinksBridge.instance.launchModule(spec.flavor);
    if (!mounted) return;
    if (res == SuiteLaunchTarget.failed) {
      showTopForegroundNotice(
        context,
        message: 'Could not open ${spec.displayName}',
        textDirection: t.textDirection,
        isError: true,
      );
    }
  }

  void _setDownloadState(String id, _FlavorDownloadState next) {
    if (!mounted) return;
    setState(() {
      _downloads[id] = next;
    });
  }

  void _cancelDownload(String id) {
    final token = _cancelTokens.remove(id);
    token?.cancel();
    _setDownloadState(id, const _FlavorDownloadState());
  }

  Future<void> _startInAppInstall(
    AppFlavorSpec spec,
    String apkUrl,
    _FlavorReleaseEntry? entry,
  ) async {
    if (!SuiteLinksBridge.instance.isNativeAndroid) {
      await _openUrl(apkUrl, '${spec.displayName} APK');
      return;
    }

    final existing = _downloads[spec.id];
    if (existing != null && existing.isBusy) return;

    // If we already downloaded a verified APK (e.g. after returning from Unknown Sources),
    // jump straight to launching Android's installer without downloading again.
    if (existing != null &&
        existing.filePath != null &&
        (existing.status == _FlavorDownloadStatus.readyToInstall ||
            existing.status == _FlavorDownloadStatus.permissionRequired)) {
      await _launchInstaller(spec, existing.filePath!, entry);
      return;
    }

    final t = ref.read(stringsProvider);
    final token = ApkDownloadCancelToken();
    _cancelTokens[spec.id]?.cancel();
    _cancelTokens[spec.id] = token;

    int lastUiUpdateMs = 0;
    _setDownloadState(
      spec.id,
      const _FlavorDownloadState(
        status: _FlavorDownloadStatus.downloading,
        progress: 0.0,
      ),
    );

    final path = await AndroidUpdaterBridge.instance.downloadApk(
      url: apkUrl,
      fileName: spec.apkFileName,
      cancelToken: token,
      onProgress: (progress) {
        final now = DateTime.now().millisecondsSinceEpoch;
        if (progress != null &&
            progress < 1.0 &&
            now - lastUiUpdateMs < 120) {
          return;
        }
        lastUiUpdateMs = now;
        final prev = _downloads[spec.id] ?? const _FlavorDownloadState();
        _setDownloadState(
          spec.id,
          prev.copyWith(
            status: _FlavorDownloadStatus.downloading,
            progress: progress,
            clearProgress: progress == null,
            clearErrorText: true,
          ),
        );
      },
      onBytesProgress: (received, total) {
        final prev = _downloads[spec.id] ?? const _FlavorDownloadState();
        _downloads[spec.id] = prev.copyWith(
          receivedBytes: received,
          totalBytes: total,
        );
      },
    );

    _cancelTokens.remove(spec.id);
    if (!mounted || token.isCancelled) return;

    if (path == null || path.isEmpty) {
      _setDownloadState(
        spec.id,
        const _FlavorDownloadState(
          status: _FlavorDownloadStatus.error,
          errorText: 'Download failed. Check connection or open in browser.',
        ),
      );
      showTopForegroundNotice(
        context,
        message: 'Could not download ${spec.displayName} APK',
        textDirection: t.textDirection,
        isError: true,
      );
      return;
    }

    await _launchInstaller(spec, path, entry);
  }

  Future<void> _launchInstaller(
    AppFlavorSpec spec,
    String filePath,
    _FlavorReleaseEntry? entry,
  ) async {
    final t = ref.read(stringsProvider);
    _setDownloadState(
      spec.id,
      _FlavorDownloadState(
        status: _FlavorDownloadStatus.installing,
        progress: 1.0,
        filePath: filePath,
      ),
    );

    final res = await AndroidUpdaterBridge.instance.installApk(
      filePath,
      expectedBuildNumber:
          (entry != null && entry.buildNumber > 0) ? entry.buildNumber : null,
      expectedPackageName: spec.androidPackageId,
    );

    if (!mounted) return;
    switch (res) {
      case ApkInstallResult.started:
        _setDownloadState(
          spec.id,
          _FlavorDownloadState(
            status: _FlavorDownloadStatus.readyToInstall,
            progress: 1.0,
            filePath: filePath,
          ),
        );
        showTopForegroundNotice(
          context,
          message: 'Opening installer for ${spec.displayName}',
          textDirection: t.textDirection,
          icon: Icons.system_update_alt_rounded,
        );
        break;
      case ApkInstallResult.permissionRequired:
        _setDownloadState(
          spec.id,
          _FlavorDownloadState(
            status: _FlavorDownloadStatus.permissionRequired,
            progress: 1.0,
            filePath: filePath,
          ),
        );
        showTopForegroundNotice(
          context,
          message:
              'Allow "Install unknown apps", then return and tap Install Now.',
          textDirection: t.textDirection,
          icon: Icons.admin_panel_settings_rounded,
        );
        break;
      case ApkInstallResult.signatureMismatch:
        _setDownloadState(
          spec.id,
          const _FlavorDownloadState(
            status: _FlavorDownloadStatus.error,
            errorText:
                'Installed app uses a different signing key. Uninstall it first.',
          ),
        );
        showTopForegroundNotice(
          context,
          message:
              '${spec.displayName} signature differs from the installed copy.',
          textDirection: t.textDirection,
          isError: true,
        );
        break;
      case ApkInstallResult.versionDowngrade:
        _setDownloadState(
          spec.id,
          const _FlavorDownloadState(
            status: _FlavorDownloadStatus.error,
            errorText: 'A newer version is already installed on this device.',
          ),
        );
        showTopForegroundNotice(
          context,
          message: '${spec.displayName} is already up to date.',
          textDirection: t.textDirection,
          icon: Icons.check_circle_rounded,
        );
        break;
      case ApkInstallResult.packageMismatch:
        _setDownloadState(
          spec.id,
          const _FlavorDownloadState(
            status: _FlavorDownloadStatus.error,
            errorText: 'Downloaded APK does not match this app package.',
          ),
        );
        showTopForegroundNotice(
          context,
          message: 'Downloaded APK did not match ${spec.displayName}.',
          textDirection: t.textDirection,
          isError: true,
        );
        break;
      case ApkInstallResult.staleApk:
        _setDownloadState(
          spec.id,
          const _FlavorDownloadState(
            status: _FlavorDownloadStatus.error,
            errorText: 'Server returned an older APK build. Try again shortly.',
          ),
        );
        break;
      case ApkInstallResult.corruptApk:
        _setDownloadState(
          spec.id,
          const _FlavorDownloadState(
            status: _FlavorDownloadStatus.error,
            errorText: 'Downloaded file was incomplete or corrupted.',
          ),
        );
        break;
      case ApkInstallResult.failed:
        _setDownloadState(
          spec.id,
          const _FlavorDownloadState(
            status: _FlavorDownloadStatus.error,
            errorText: 'Could not launch installer. Try opening in browser.',
          ),
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final activeFlavor = AppFlavorConfig.active;
    final bool isAndroidNative = SuiteLinksBridge.instance.isNativeAndroid;

    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: cs.outlineVariant,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppBranding.headerEmerald.withValues(alpha: 0.25),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.asset(
                  AppBranding.logoAsset,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ibadia App Suite',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Open online or download standalone APKs',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                style: IconButton.styleFrom(
                  backgroundColor: cs.surfaceContainerHighest,
                  foregroundColor: cs.onSurface,
                ),
                icon: Icon(
                  Icons.close_rounded,
                  color: cs.onSurface,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            controller: widget.scrollController,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            itemCount: AppFlavorConfig.all.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final spec = AppFlavorConfig.all[index];
              final isCurrent = spec.flavor == activeFlavor;
              final isInstalled = _installedIds.contains(spec.id);
              final entry = _catalog[spec.id];
              final apkUrl =
                  (entry?.apkUrl != null && entry!.apkUrl!.isNotEmpty)
                      ? entry.apkUrl!
                      : spec.defaultApkUrl;
              final webUrl =
                  (entry?.webUrl != null && entry!.webUrl!.isNotEmpty)
                      ? entry.webUrl!
                      : spec.webUrl;
              final sizeText = entry?.apkSizeMb != null
                  ? '${entry!.apkSizeMb!.toStringAsFixed(1)} MB APK'
                  : (_loading ? 'Checking size...' : 'Standalone APK');
              final dl = _downloads[spec.id] ?? const _FlavorDownloadState();
              final bool isDownloading =
                  dl.status == _FlavorDownloadStatus.downloading;
              final bool isInstalling =
                  dl.status == _FlavorDownloadStatus.installing;
              final bool isReadyToInstall =
                  dl.status == _FlavorDownloadStatus.readyToInstall ||
                      dl.status == _FlavorDownloadStatus.permissionRequired;
              final bool isDlError = dl.status == _FlavorDownloadStatus.error;

              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isCurrent
                      ? AppBranding.headerEmerald.withValues(alpha: 0.08)
                      : cs.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isCurrent
                        ? AppBranding.headerEmerald.withValues(alpha: 0.65)
                        : cs.outlineVariant.withValues(alpha: 0.6),
                    width: isCurrent ? 1.4 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppBranding.headerEmerald
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            spec.icon,
                            color: AppBranding.headerEmerald,
                            size: 21,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      spec.displayName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                  ),
                                  if (isCurrent) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppBranding.headerEmerald,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: const Text(
                                        'Current',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ] else if (isInstalled) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppBranding.primaryEmerald
                                            .withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: const Text(
                                        'Installed',
                                        style: TextStyle(
                                          color: AppBranding.headerEmerald,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${spec.needsOpenCv ? 'Full media engine' : 'Ultra-lightweight'} · $sizeText',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: cs.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      spec.description,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.38,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (isDownloading || isInstalling) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: isInstalling ? null : dl.progress,
                          minHeight: 6,
                          backgroundColor:
                              AppBranding.headerEmerald.withValues(alpha: 0.14),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            AppBranding.headerEmerald,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              isInstalling
                                  ? 'Verifying APK & opening installer...'
                                  : dl.totalBytes > 0
                                      ? 'Downloading ${_formatBytesMb(dl.receivedBytes)} / ${_formatBytesMb(dl.totalBytes)} MB (${((dl.progress ?? 0) * 100).round()}%)'
                                      : 'Downloading ${_formatBytesMb(dl.receivedBytes)} MB...',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (isDownloading)
                            TextButton(
                              onPressed: () => _cancelDownload(spec.id),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text('Cancel'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ] else if (dl.status ==
                        _FlavorDownloadStatus.permissionRequired) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.amber.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          'Enable "Install unknown apps" in Android Settings, then tap Install Now.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cs.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ] else if (isDlError && dl.errorText != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: cs.errorContainer.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                dl.errorText!,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: cs.onErrorContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () =>
                                  _openUrl(apkUrl, '${spec.displayName} APK'),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: cs.onErrorContainer,
                              ),
                              child: const Text('Browser'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: isCurrent && kIsWeb
                                ? null
                                : () => isAndroidNative && isInstalled
                                    ? _openSmart(spec)
                                    : _openUrl(webUrl, spec.displayName),
                            icon: Icon(
                              isAndroidNative && isInstalled
                                  ? Icons.launch_rounded
                                  : Icons.public_rounded,
                              size: 16,
                            ),
                            label: Text(
                              isCurrent && kIsWeb
                                  ? 'Open Now'
                                  : (isAndroidNative && isInstalled
                                      ? 'Open App'
                                      : 'Web App'),
                              overflow: TextOverflow.ellipsis,
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 9,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: dl.isBusy
                                ? null
                                : () => isAndroidNative
                                    ? _startInAppInstall(spec, apkUrl, entry)
                                    : _openUrl(
                                        apkUrl, '${spec.displayName} APK'),
                            icon: Icon(
                              isReadyToInstall
                                  ? Icons.install_mobile_rounded
                                  : (isDownloading || isInstalling)
                                      ? Icons.downloading_rounded
                                      : Icons.android_rounded,
                              size: 16,
                            ),
                            label: Text(
                              isDownloading
                                  ? 'Downloading...'
                                  : isInstalling
                                      ? 'Installing...'
                                      : isReadyToInstall
                                          ? 'Install Now'
                                          : isDlError
                                              ? 'Retry APK'
                                              : (isInstalled
                                                  ? 'Update APK'
                                                  : 'Get APK'),
                              overflow: TextOverflow.ellipsis,
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppBranding.headerEmerald,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 9,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
