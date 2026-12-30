import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class AndroidVersionInfo {
  final String packageName;
  final String versionName;
  final int versionCode;
  final String signingCertSha256;

  const AndroidVersionInfo({
    this.packageName = '',
    required this.versionName,
    required this.versionCode,
    this.signingCertSha256 = '',
  });
}

enum ApkInstallResult {
  started,
  permissionRequired,
  signatureMismatch,
  versionDowngrade,
  packageMismatch,
  corruptApk,
  staleApk,
  failed,
}

class ApkDownloadCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get isCancelled => _cancelled;

  void attach(void Function() onCancel) {
    _onCancel = onCancel;
    if (_cancelled) {
      try {
        onCancel();
      } catch (_) {}
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final cb = _onCancel;
    _onCancel = null;
    if (cb != null) {
      try {
        cb();
      } catch (_) {}
    }
  }
}

/// Native Android self-updater using MethodChannel `com.ibadia/app_updater`
/// implemented in `MainActivity.kt` + `FileProvider`.
class AndroidUpdaterBridge {
  const AndroidUpdaterBridge._();

  static const AndroidUpdaterBridge instance = AndroidUpdaterBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.ibadia/app_updater');

  bool get isSupported => Platform.isAndroid;

  Future<AndroidVersionInfo?> getAppVersionInfo() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getAppVersionInfo',
      );
      if (raw == null) return null;
      final packageName = (raw['packageName'] ?? '').toString().trim();
      final versionName = (raw['versionName'] ?? '').toString();
      final rawCode = raw['versionCode'];
      final int versionCode = rawCode is int
          ? rawCode
          : int.tryParse(rawCode?.toString() ?? '') ?? 0;
      final signingCertSha256 =
          (raw['signingCertSha256'] ?? '').toString().trim().toLowerCase();
      if (versionCode <= 0) return null;
      return AndroidVersionInfo(
        packageName: packageName,
        versionName: versionName,
        versionCode: versionCode,
        signingCertSha256: signingCertSha256,
      );
    } catch (_) {
      return null;
    }
  }

  Future<String?> downloadApk({
    required String url,
    required void Function(double? progress) onProgress,
    String fileName = 'Ibadia-latest.apk',
    void Function(int receivedBytes, int totalBytes)? onBytesProgress,
    ApkDownloadCancelToken? cancelToken,
  }) async {
    if (!Platform.isAndroid) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    if (cancelToken?.isCancelled == true) return null;

    final dirPath = await _channel.invokeMethod<String>('getUpdateCacheDir');
    if (dirPath == null || dirPath.isEmpty) return null;

    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final resolvedName =
        safeName.toLowerCase().endsWith('.apk') ? safeName : '$safeName.apk';
    final partFile = File('$dirPath/$resolvedName.part');
    final finalFile = File('$dirPath/$resolvedName');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final client = http.Client();
    cancelToken?.attach(() => client.close());
    IOSink? sink;
    try {
      final request = http.Request('GET', uri);
      request.headers['Cache-Control'] = 'no-cache, no-store, must-revalidate';
      request.headers['Pragma'] = 'no-cache';
      request.headers['User-Agent'] = 'Ibadia-Android-Updater/1.0';
      final response =
          await client.send(request).timeout(const Duration(seconds: 30));

      if (cancelToken?.isCancelled == true) {
        return null;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }

      final totalBytes = response.contentLength ?? -1;
      int received = 0;
      final IOSink fileSink = partFile.openWrite();
      sink = fileSink;

      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 45))) {
        if (cancelToken?.isCancelled == true) {
          await fileSink.close();
          sink = null;
          if (await partFile.exists()) await partFile.delete();
          return null;
        }
        fileSink.add(chunk);
        received += chunk.length;
        onBytesProgress?.call(received, totalBytes);
        if (totalBytes > 0) {
          onProgress((received / totalBytes).clamp(0.0, 1.0).toDouble());
        } else {
          onProgress(null);
        }
      }

      await fileSink.flush();
      await fileSink.close();
      sink = null;

      if (cancelToken?.isCancelled == true) {
        if (await partFile.exists()) await partFile.delete();
        return null;
      }
      if (received < 100 * 1024) {
        if (await partFile.exists()) await partFile.delete();
        return null;
      }
      if (totalBytes > 0 && received < totalBytes) {
        if (await partFile.exists()) await partFile.delete();
        return null;
      }

      // Verify ZIP/APK signature ('PK') so HTML error pages are never sent to PackageInstaller.
      final raf = await partFile.open(mode: FileMode.read);
      try {
        final header = await raf.read(2);
        if (header.length < 2 || header[0] != 0x50 || header[1] != 0x4B) {
          if (await partFile.exists()) await partFile.delete();
          return null;
        }
      } finally {
        await raf.close();
      }

      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalFile.path);
      onProgress(1.0);
      return finalFile.path;
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      return null;
    } finally {
      client.close();
    }
  }

  Future<bool> canRequestPackageInstalls() async {
    if (!Platform.isAndroid) return false;
    try {
      final allowed = await _channel.invokeMethod<bool>(
        'canRequestPackageInstalls',
      );
      return allowed ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<ApkInstallResult> installApk(
    String filePath, {
    int? expectedBuildNumber,
    String? expectedPackageName,
  }) async {
    if (!Platform.isAndroid) return ApkInstallResult.failed;
    try {
      final status = await _channel.invokeMethod<String>(
        'installApk',
        {
          'filePath': filePath,
          if (expectedBuildNumber != null && expectedBuildNumber > 0)
            'expectedBuildNumber': expectedBuildNumber,
          if (expectedPackageName != null &&
              expectedPackageName.trim().isNotEmpty)
            'expectedPackageName': expectedPackageName.trim(),
        },
      );
      switch (status) {
        case 'started':
          return ApkInstallResult.started;
        case 'permission_required':
          return ApkInstallResult.permissionRequired;
        case 'signature_mismatch':
          return ApkInstallResult.signatureMismatch;
        case 'version_downgrade':
          return ApkInstallResult.versionDowngrade;
        case 'package_mismatch':
          return ApkInstallResult.packageMismatch;
        case 'stale_apk':
          try {
            final f = File(filePath);
            if (await f.exists()) await f.delete();
          } catch (_) {}
          return ApkInstallResult.staleApk;
        case 'corrupt_apk':
          try {
            final f = File(filePath);
            if (await f.exists()) await f.delete();
          } catch (_) {}
          return ApkInstallResult.corruptApk;
        default:
          return ApkInstallResult.failed;
      }
    } catch (_) {
      return ApkInstallResult.failed;
    }
  }

  Future<void> clearUpdateCache() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('clearUpdateCache');
    } catch (_) {}
  }

  Future<bool> openAppUninstallOrInfo() async {
    if (!Platform.isAndroid) return false;
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openAppUninstallOrInfo',
      );
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openExternalUrl(String url) async {
    if (!Platform.isAndroid || url.trim().isEmpty) return false;
    try {
      final opened = await _channel.invokeMethod<bool>(
        'openExternalUrl',
        {'url': url},
      );
      return opened ?? false;
    } catch (_) {
      return false;
    }
  }
}
