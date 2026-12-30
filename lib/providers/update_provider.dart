import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../core/config/app_branding.dart';
import '../core/config/app_flavor.dart';
import '../services/android_updater_bridge.dart';
import '../services/web_platform_bridge.dart';

class AppUpdateState {
  final String currentVersion;
  final int currentBuildNumber;
  final String? installedPackageName;
  final String? installedCertSha256;
  final String? remoteCertSha256;
  final bool isChecking;
  final bool isDownloading;
  final bool isInstalling;
  final double? downloadProgress;
  final bool updateAvailable;
  final String? latestVersion;
  final int? latestBuildNumber;
  final String? downloadUrl;
  final String? downloadedApkPath;
  final bool needsInstallPermission;
  final bool signatureMismatch;
  final String? errorMessage;
  final UpdateCheckOutcome? lastManualOutcome;

  const AppUpdateState({
    this.currentVersion = AppBranding.appVersion,
    this.currentBuildNumber = AppBranding.appBuildNumber,
    this.installedPackageName,
    this.installedCertSha256,
    this.remoteCertSha256,
    this.isChecking = false,
    this.isDownloading = false,
    this.isInstalling = false,
    this.downloadProgress,
    this.updateAvailable = false,
    this.latestVersion,
    this.latestBuildNumber,
    this.downloadUrl,
    this.downloadedApkPath,
    this.needsInstallPermission = false,
    this.signatureMismatch = false,
    this.errorMessage,
    this.lastManualOutcome,
  });

  bool get isBusy => isChecking || isDownloading || isInstalling;

  AppUpdateState copyWith({
    String? currentVersion,
    int? currentBuildNumber,
    String? installedPackageName,
    String? installedCertSha256,
    String? remoteCertSha256,
    bool? isChecking,
    bool? isDownloading,
    bool? isInstalling,
    double? downloadProgress,
    bool clearDownloadProgress = false,
    bool? updateAvailable,
    String? latestVersion,
    int? latestBuildNumber,
    String? downloadUrl,
    String? downloadedApkPath,
    bool clearDownloadedApkPath = false,
    bool? needsInstallPermission,
    bool? signatureMismatch,
    String? errorMessage,
    bool clearError = false,
    UpdateCheckOutcome? lastManualOutcome,
    bool clearLastManualOutcome = false,
  }) {
    return AppUpdateState(
      currentVersion: currentVersion ?? this.currentVersion,
      currentBuildNumber: currentBuildNumber ?? this.currentBuildNumber,
      installedPackageName: installedPackageName ?? this.installedPackageName,
      installedCertSha256: installedCertSha256 ?? this.installedCertSha256,
      remoteCertSha256: remoteCertSha256 ?? this.remoteCertSha256,
      isChecking: isChecking ?? this.isChecking,
      isDownloading: isDownloading ?? this.isDownloading,
      isInstalling: isInstalling ?? this.isInstalling,
      downloadProgress: clearDownloadProgress
          ? null
          : (downloadProgress ?? this.downloadProgress),
      updateAvailable: updateAvailable ?? this.updateAvailable,
      latestVersion: latestVersion ?? this.latestVersion,
      latestBuildNumber: latestBuildNumber ?? this.latestBuildNumber,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      downloadedApkPath: clearDownloadedApkPath
          ? null
          : (downloadedApkPath ?? this.downloadedApkPath),
      needsInstallPermission:
          needsInstallPermission ?? this.needsInstallPermission,
      signatureMismatch: signatureMismatch ?? this.signatureMismatch,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      lastManualOutcome: clearLastManualOutcome
          ? null
          : (lastManualOutcome ?? this.lastManualOutcome),
    );
  }
}

enum UpdateCheckOutcome {
  updateAvailable,
  upToDate,
  unavailable,
}

class AppUpdateNotifier extends StateNotifier<AppUpdateState> {
  DateTime? _lastCheckAt;
  Future<UpdateCheckOutcome>? _inFlightCheck;

  AppUpdateNotifier() : super(const AppUpdateState()) {
    _hydrateLocalVersion();
  }

  Future<void> _hydrateLocalVersion() async {
    if (!kIsWeb && AndroidUpdaterBridge.instance.isSupported) {
      final info = await AndroidUpdaterBridge.instance.getAppVersionInfo();
      if (info != null) {
        final effectiveBuild = info.versionCode > 0
            ? info.versionCode
            : state.currentBuildNumber;
        state = state.copyWith(
          currentVersion:
              info.versionName.isNotEmpty ? info.versionName : null,
          currentBuildNumber: effectiveBuild,
          installedPackageName:
              info.packageName.isNotEmpty ? info.packageName : null,
          installedCertSha256: info.signingCertSha256.isNotEmpty
              ? info.signingCertSha256
              : null,
        );
      }
    }
  }

  static int _parseBuildNumber(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString().trim() ?? '') ?? 0;
  }

  static int _compareSemver(String a, String b) {
    List<int> parse(String v) => v
        .split('+')[0]
        .split('-')[0]
        .split('.')
        .map((p) => int.tryParse(p.trim()) ?? 0)
        .toList();
    final pa = parse(a);
    final pb = parse(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (int i = 0; i < len; i++) {
      final av = i < pa.length ? pa[i] : 0;
      final bv = i < pb.length ? pb[i] : 0;
      if (av != bv) return av.compareTo(bv);
    }
    return 0;
  }

  /// Automatically re-checks when the app returns to foreground after [minInterval].
  Future<void> checkForUpdatesIfStale({
    Duration minInterval = const Duration(minutes: 15),
  }) async {
    if (state.isBusy || state.needsInstallPermission) return;
    final last = _lastCheckAt;
    if (last != null && DateTime.now().difference(last) < minInterval) {
      return;
    }
    await checkForUpdates(silent: true);
  }

  /// Checks whether a newer build exists on GitHub Releases / Vercel fallback (Android)
  /// or `/app_version.json` (Web/PWA).
  Future<UpdateCheckOutcome> checkForUpdates({bool silent = true}) async {
    if (state.isDownloading || state.isInstalling) {
      return state.updateAvailable
          ? UpdateCheckOutcome.updateAvailable
          : UpdateCheckOutcome.upToDate;
    }

    final existing = _inFlightCheck;
    if (existing != null) {
      final outcome = await existing;
      if (!silent && mounted) {
        state = state.copyWith(lastManualOutcome: outcome);
      }
      return outcome;
    }

    final future = _runUpdateCheck(silent: silent);
    _inFlightCheck = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightCheck, future)) {
        _inFlightCheck = null;
      }
    }
  }

  Future<UpdateCheckOutcome> _runUpdateCheck({required bool silent}) async {
    state = state.copyWith(
      isChecking: true,
      clearError: true,
      clearLastManualOutcome: !silent,
    );

    try {
      await _hydrateLocalVersion();

      final List<String> manifestUrls = _resolveManifestUrls();
      if (manifestUrls.isEmpty) {
        state = state.copyWith(
          isChecking: false,
          lastManualOutcome: silent ? null : UpdateCheckOutcome.unavailable,
        );
        return UpdateCheckOutcome.unavailable;
      }

      Map<String, dynamic>? bestManifest;
      int bestBuild = -1;
      String bestVersion = '';
      String? lastError;
      final expectedPkg = (state.installedPackageName ?? '').trim();

      for (final manifestUrl in manifestUrls) {
        try {
          final baseUri = Uri.parse(manifestUrl);
          final bustedUri = baseUri.replace(
            queryParameters: {
              ...baseUri.queryParameters,
              't': DateTime.now().millisecondsSinceEpoch.toString(),
            },
          );

          final response = await http.get(
            bustedUri,
            headers: const {
              'Accept': 'application/json',
              'Cache-Control': 'no-cache, no-store, must-revalidate',
              'Pragma': 'no-cache',
            },
          ).timeout(const Duration(seconds: 12));

          if (response.statusCode != 200) {
            lastError = 'HTTP ${response.statusCode}';
            continue;
          }

          final trimmedBody = response.body.trimLeft();
          if (!trimmedBody.startsWith('{')) {
            lastError = 'invalid_manifest';
            continue;
          }

          final parsed = jsonDecode(trimmedBody);
          if (parsed is! Map<String, dynamic>) {
            lastError = 'invalid_manifest';
            continue;
          }

          // When reading the unified versions.json catalog, unwrap this flavor's entry.
          Map<String, dynamic> effectiveManifest = parsed;
          final rawApps = parsed['apps'];
          if (rawApps is Map<String, dynamic>) {
            final activeId = AppFlavorConfig.currentSpec.id;
            final entry = rawApps[activeId];
            if (entry is Map<String, dynamic>) {
              effectiveManifest = entry;
            } else {
              lastError = 'flavor_missing_in_catalog';
              continue;
            }
          }

          final int candidateBuild =
              _parseBuildNumber(effectiveManifest['buildNumber']);
          final String candidateVersion =
              (effectiveManifest['version'] ?? '').toString().trim();
          final String candidatePkg =
              (effectiveManifest['packageName'] ?? '').toString().trim();

          if (!kIsWeb) {
            // Reject Flutter's web version.json or any manifest missing a valid Android buildNumber.
            if (candidateBuild <= 0) {
              lastError = 'invalid_manifest';
              continue;
            }
            if (candidatePkg.isNotEmpty &&
                expectedPkg.isNotEmpty &&
                candidatePkg != expectedPkg) {
              lastError = 'package_mismatch';
              continue;
            }
          }

          final bool isBetter = bestManifest == null ||
              candidateBuild > bestBuild ||
              (candidateBuild == bestBuild &&
                  _compareSemver(candidateVersion, bestVersion) > 0);
          if (isBetter) {
            bestManifest = effectiveManifest;
            bestBuild = candidateBuild;
            bestVersion = candidateVersion;
          }
        } catch (e) {
          lastError = e.toString();
        }
      }

      if (bestManifest == null) {
        state = state.copyWith(
          isChecking: false,
          errorMessage: silent ? null : (lastError ?? 'unavailable'),
          lastManualOutcome: silent ? null : UpdateCheckOutcome.unavailable,
        );
        return UpdateCheckOutcome.unavailable;
      }

      _lastCheckAt = DateTime.now();

      final remoteVersion = bestVersion.isNotEmpty
          ? bestVersion
          : AppBranding.appVersion;
      final int remoteBuild = bestBuild > 0 ? bestBuild : 0;
      final String remoteCommit =
          (bestManifest['commit'] ?? '').toString().trim();
      final String remotePkg =
          (bestManifest['packageName'] ?? '').toString().trim();
      final String remoteCertSha256 =
          (bestManifest['signingCertSha256'] ?? '')
              .toString()
              .trim()
              .toLowerCase();

      final String? remoteApkUrl = bestManifest['apkUrl']?.toString().trim();
      final resolvedDownloadUrl =
          (remoteApkUrl != null && remoteApkUrl.isNotEmpty)
              ? remoteApkUrl
              : AppFlavorConfig.currentSpec.defaultApkUrl;

      final localCert = (state.installedCertSha256 ?? '').trim().toLowerCase();
      final bool certConflict = !kIsWeb &&
          localCert.isNotEmpty &&
          remoteCertSha256.isNotEmpty &&
          localCert != remoteCertSha256;
      final bool pkgConflict = !kIsWeb &&
          expectedPkg.isNotEmpty &&
          remotePkg.isNotEmpty &&
          expectedPkg != remotePkg;
      final bool hasSignatureConflict = certConflict || pkgConflict;

      final bool hasNewerBuild = remoteBuild > state.currentBuildNumber;
      final bool hasNewerSemver = remoteBuild == state.currentBuildNumber &&
          _compareSemver(remoteVersion, state.currentVersion) > 0;
      final bool hasNewerWebCommit = kIsWeb &&
          remoteCommit.isNotEmpty &&
          AppBranding.appCommit.isNotEmpty &&
          remoteCommit != AppBranding.appCommit;

      if (hasNewerBuild || hasNewerSemver || hasNewerWebCommit) {
        final bool buildChanged = state.latestBuildNumber != remoteBuild;
        state = state.copyWith(
          isChecking: false,
          updateAvailable: true,
          latestVersion: remoteVersion,
          latestBuildNumber:
              remoteBuild > 0 ? remoteBuild : state.currentBuildNumber,
          remoteCertSha256:
              remoteCertSha256.isNotEmpty ? remoteCertSha256 : null,
          downloadUrl: resolvedDownloadUrl,
          clearDownloadedApkPath: buildChanged,
          needsInstallPermission:
              buildChanged ? false : state.needsInstallPermission,
          signatureMismatch: hasSignatureConflict,
          lastManualOutcome:
              silent ? null : UpdateCheckOutcome.updateAvailable,
        );
        return UpdateCheckOutcome.updateAvailable;
      }

      if (!kIsWeb) {
        await AndroidUpdaterBridge.instance.clearUpdateCache();
      }

      state = state.copyWith(
        isChecking: false,
        updateAvailable: false,
        latestVersion: remoteVersion,
        latestBuildNumber: remoteBuild,
        remoteCertSha256:
            remoteCertSha256.isNotEmpty ? remoteCertSha256 : null,
        clearDownloadedApkPath: true,
        needsInstallPermission: false,
        signatureMismatch: false,
        lastManualOutcome: silent ? null : UpdateCheckOutcome.upToDate,
      );
      return UpdateCheckOutcome.upToDate;
    } catch (e) {
      state = state.copyWith(
        isChecking: false,
        errorMessage: silent ? null : e.toString(),
        lastManualOutcome: silent ? null : UpdateCheckOutcome.unavailable,
      );
      return UpdateCheckOutcome.unavailable;
    }
  }

  void clearManualOutcome() {
    state = state.copyWith(clearLastManualOutcome: true);
  }

  List<String> _resolveManifestUrls() {
    if (kIsWeb) {
      final origin = WebPlatformBridge.instance.currentWebUrl;
      if (origin.isEmpty) return const [];
      final cleanOrigin = origin.replaceAll(RegExp(r'/+$'), '');
      return ['$cleanOrigin/app_version.json'];
    }
    if (!AppFlavorConfig.currentSpec.isFullSuite) {
      return AppFlavorConfig.catalogManifestCandidateUrls;
    }
    return AppBranding.androidManifestCandidateUrls;
  }

  /// Executes 1-click update:
  /// - Web/PWA: clears service worker caches and reloads the newest deploy.
  /// - Android APK: downloads `latest/Ibadia.apk` with live progress, verifies
  ///   package/signature compatibility, then launches Android's PackageInstaller.
  Future<void> performOneClickUpdate() async {
    if (kIsWeb) {
      state = state.copyWith(isInstalling: true, clearError: true);
      await WebPlatformBridge.instance.applyWebUpdate();
      state = state.copyWith(isInstalling: false);
      return;
    }

    if (state.signatureMismatch) {
      state = state.copyWith(errorMessage: 'signature_mismatch');
      return;
    }

    // If APK was already downloaded and user just granted install permission, install right away.
    final cachedPath = state.downloadedApkPath;
    if (cachedPath != null && state.needsInstallPermission) {
      await _installApkFile(cachedPath);
      return;
    }

    final apkCandidates =
        AppFlavorConfig.apkCandidateUrlsForActive(state.downloadUrl);
    if (apkCandidates.isEmpty) {
      state = state.copyWith(errorMessage: 'missing_apk_url');
      return;
    }

    state = state.copyWith(
      isDownloading: true,
      downloadProgress: 0.0,
      needsInstallPermission: false,
      clearDownloadedApkPath: true,
      clearError: true,
    );

    String? filePath;
    final int targetBuild = state.latestBuildNumber ?? 0;
    final String cacheStamp = DateTime.now().millisecondsSinceEpoch.toString();
    ApkInstallResult? lastInstallResult;

    for (final rawApkUrl in apkCandidates) {
      final baseUri = Uri.tryParse(rawApkUrl);
      final bustedUrl = baseUri != null
          ? baseUri.replace(
              queryParameters: {
                ...baseUri.queryParameters,
                if (targetBuild > 0) 'v': targetBuild.toString(),
                't': cacheStamp,
              },
            ).toString()
          : rawApkUrl;

      state = state.copyWith(
        isDownloading: true,
        downloadProgress: 0.0,
        clearError: true,
      );

      filePath = await AndroidUpdaterBridge.instance.downloadApk(
        url: bustedUrl,
        onProgress: (p) {
          if (mounted) {
            state = state.copyWith(downloadProgress: p);
          }
        },
      );
      if (filePath == null) continue;

      state = state.copyWith(
        isDownloading: false,
        downloadedApkPath: filePath,
      );

      lastInstallResult = await _installApkFile(filePath);
      if (lastInstallResult != ApkInstallResult.staleApk &&
          lastInstallResult != ApkInstallResult.corruptApk) {
        return;
      }
    }

    state = state.copyWith(
      isDownloading: false,
      clearDownloadProgress: true,
      errorMessage: lastInstallResult == ApkInstallResult.staleApk
          ? 'stale_apk'
          : (lastInstallResult == ApkInstallResult.corruptApk
              ? 'corrupt_apk'
              : 'download_failed'),
    );
  }

  /// Automatically resumes APK installation when the user returns from
  /// Android Settings after granting "Install unknown apps".
  Future<void> resumePendingInstallIfPermitted() async {
    if (kIsWeb ||
        !state.needsInstallPermission ||
        state.signatureMismatch ||
        state.isInstalling ||
        state.isDownloading) {
      return;
    }
    final cachedPath = state.downloadedApkPath;
    if (cachedPath == null || cachedPath.isEmpty) return;
    final permitted =
        await AndroidUpdaterBridge.instance.canRequestPackageInstalls();
    if (permitted && mounted) {
      await _installApkFile(cachedPath);
    }
  }

  Future<ApkInstallResult> _installApkFile(String filePath) async {
    state = state.copyWith(isInstalling: true, clearError: true);
    final res = await AndroidUpdaterBridge.instance.installApk(
      filePath,
      expectedBuildNumber: state.latestBuildNumber,
    );
    if (!mounted) return res;

    switch (res) {
      case ApkInstallResult.started:
        state = state.copyWith(
          isInstalling: false,
          needsInstallPermission: false,
          signatureMismatch: false,
        );
      case ApkInstallResult.permissionRequired:
        state = state.copyWith(
          isInstalling: false,
          needsInstallPermission: true,
        );
      case ApkInstallResult.signatureMismatch:
        state = state.copyWith(
          isInstalling: false,
          signatureMismatch: true,
          errorMessage: 'signature_mismatch',
        );
      case ApkInstallResult.versionDowngrade:
        state = state.copyWith(
          isInstalling: false,
          errorMessage: 'version_downgrade',
        );
      case ApkInstallResult.packageMismatch:
        state = state.copyWith(
          isInstalling: false,
          signatureMismatch: true,
          errorMessage: 'package_mismatch',
        );
      case ApkInstallResult.staleApk:
        state = state.copyWith(
          isInstalling: false,
          clearDownloadedApkPath: true,
          errorMessage: 'stale_apk',
        );
      case ApkInstallResult.corruptApk:
        state = state.copyWith(
          isInstalling: false,
          clearDownloadedApkPath: true,
          errorMessage: 'corrupt_apk',
        );
      case ApkInstallResult.failed:
        state = state.copyWith(
          isInstalling: false,
          errorMessage: 'install_failed',
        );
    }
    return res;
  }

  Future<bool> openAppUninstallOrInfo() async {
    if (kIsWeb) return false;
    return AndroidUpdaterBridge.instance.openAppUninstallOrInfo();
  }

  Future<void> openApkInBrowserFallback() async {
    final apkUrl = (state.downloadUrl != null && state.downloadUrl!.isNotEmpty)
        ? state.downloadUrl!
        : AppFlavorConfig.currentSpec.defaultApkUrl;
    if (apkUrl.isEmpty) return;

    if (kIsWeb) {
      WebPlatformBridge.instance.openExternalUrl(apkUrl);
    } else {
      await AndroidUpdaterBridge.instance.openExternalUrl(apkUrl);
    }
  }
}

final updateProvider =
    StateNotifierProvider<AppUpdateNotifier, AppUpdateState>((ref) {
  return AppUpdateNotifier();
});
