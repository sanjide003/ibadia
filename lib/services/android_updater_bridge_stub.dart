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

class AndroidUpdaterBridge {
  const AndroidUpdaterBridge._();

  static const AndroidUpdaterBridge instance = AndroidUpdaterBridge._();

  bool get isSupported => false;

  Future<AndroidVersionInfo?> getAppVersionInfo() async => null;

  Future<String?> downloadApk({
    required String url,
    required void Function(double? progress) onProgress,
  }) async =>
      null;

  Future<bool> canRequestPackageInstalls() async => false;

  Future<ApkInstallResult> installApk(
    String filePath, {
    int? expectedBuildNumber,
  }) async =>
      ApkInstallResult.failed;

  Future<void> clearUpdateCache() async {}

  Future<bool> openAppUninstallOrInfo() async => false;

  Future<bool> openExternalUrl(String url) async => false;
}
