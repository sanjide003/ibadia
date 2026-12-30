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

  bool get isCancelled => _cancelled;

  void attach(void Function() onCancel) {}

  void cancel() {
    _cancelled = true;
  }
}

class AndroidUpdaterBridge {
  const AndroidUpdaterBridge._();

  static const AndroidUpdaterBridge instance = AndroidUpdaterBridge._();

  bool get isSupported => false;

  Future<AndroidVersionInfo?> getAppVersionInfo() async => null;

  Future<String?> downloadApk({
    required String url,
    required void Function(double? progress) onProgress,
    String fileName = 'Ibadia-latest.apk',
    void Function(int receivedBytes, int totalBytes)? onBytesProgress,
    ApkDownloadCancelToken? cancelToken,
  }) async =>
      null;

  Future<bool> canRequestPackageInstalls() async => false;

  Future<ApkInstallResult> installApk(
    String filePath, {
    int? expectedBuildNumber,
    String? expectedPackageName,
  }) async =>
      ApkInstallResult.failed;

  Future<void> clearUpdateCache() async {}

  Future<bool> openAppUninstallOrInfo() async => false;

  Future<bool> openExternalUrl(String url) async => false;
}
