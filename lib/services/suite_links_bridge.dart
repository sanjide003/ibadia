import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/config/app_flavor.dart';
import 'android_updater_bridge.dart';
import 'web_platform_bridge.dart';

/// Parsed deep-link payload exchanged between Ibadia apps (Android intents &
/// Web query parameters).
class SuiteIncomingLink {
  final String module;
  final String? text;
  final String? lang;
  final String? noteId;

  const SuiteIncomingLink({
    required this.module,
    this.text,
    this.lang,
    this.noteId,
  });

  bool get hasText => text != null && text!.trim().isNotEmpty;
  bool get hasNoteId => noteId != null && noteId!.trim().isNotEmpty;

  factory SuiteIncomingLink.fromMap(Map<dynamic, dynamic> map) {
    return SuiteIncomingLink(
      module: (map['module'] ?? '').toString().trim().toLowerCase(),
      text: map['text']?.toString(),
      lang: map['lang']?.toString(),
      noteId: map['noteId']?.toString(),
    );
  }
}

/// Outcome of attempting to open a sibling Ibadia module/app.
enum SuiteLaunchTarget {
  standaloneApk,
  fullIbadiaApk,
  webPwa,
  failed,
}

/// Installed Android package details for a sibling (or current) Ibadia app.
class SuiteInstalledAppInfo {
  final bool isInstalled;
  final String versionName;
  final int versionCode;

  const SuiteInstalledAppInfo({
    required this.isInstalled,
    this.versionName = '',
    this.versionCode = 0,
  });

  static const SuiteInstalledAppInfo notInstalled =
      SuiteInstalledAppInfo(isInstalled: false);
}

/// Cross-app deep-linking & sibling APK detection bridge.
/// Implements the exact fallback priority:
///   1. Target standalone APK (e.g. `com.ibadia.whiteboard`)
///   2. Full Ibadia APK (`com.ibadia.ibadia`) opening directly into that module
///   3. Web PWA subpath URL (`https://ibadia.vercel.app/<module>/`)
class SuiteLinksBridge {
  SuiteLinksBridge._();

  static final SuiteLinksBridge instance = SuiteLinksBridge._();

  static const MethodChannel _channel = MethodChannel('com.ibadia/suite_links');

  void Function(SuiteIncomingLink link)? _onIncomingLink;
  bool _handlerBound = false;

  bool get isNativeAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _ensureHandlerBound() {
    if (_handlerBound || !isNativeAndroid) return;
    _handlerBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onIncomingSuiteLink' && call.arguments is Map) {
        final link = SuiteIncomingLink.fromMap(call.arguments as Map);
        _onIncomingLink?.call(link);
      }
    });
  }

  void setOnIncomingLinkHandler(void Function(SuiteIncomingLink link)? handler) {
    _ensureHandlerBound();
    _onIncomingLink = handler;
  }

  /// Reads any pending deep link received on cold launch (Android intent or
  /// Web URL query parameters such as `?text=...&lang=arabiMalayalam`).
  Future<SuiteIncomingLink?> consumeInitialLink() async {
    _ensureHandlerBound();
    if (kIsWeb) {
      final qp = Uri.base.queryParameters;
      final text = qp['text'];
      final noteId = qp['noteId'];
      if ((text != null && text.trim().isNotEmpty) ||
          (noteId != null && noteId.trim().isNotEmpty)) {
        final activeSpec = AppFlavorConfig.currentSpec;
        return SuiteIncomingLink(
          module: activeSpec.subpath.isEmpty ? 'home' : activeSpec.subpath,
          text: text,
          lang: qp['lang'],
          noteId: noteId,
        );
      }
      return null;
    }
    if (!isNativeAndroid) return null;
    try {
      final raw =
          await _channel.invokeMapMethod<dynamic, dynamic>('consumeInitialSuiteLink');
      if (raw == null) return null;
      final link = SuiteIncomingLink.fromMap(raw);
      if (link.module.isEmpty && !link.hasText && !link.hasNoteId) return null;
      return link;
    } catch (_) {
      return null;
    }
  }

  /// Checks whether a sibling Ibadia package ID is installed on Android.
  Future<bool> isAppInstalled(String packageId) async {
    final info = await getInstalledAppInfo(packageId);
    return info.isInstalled;
  }

  /// Reads installed status, versionName, and numeric versionCode for any
  /// Ibadia package ID on Android.
  Future<SuiteInstalledAppInfo> getInstalledAppInfo(String packageId) async {
    if (!isNativeAndroid || packageId.trim().isEmpty) {
      return SuiteInstalledAppInfo.notInstalled;
    }
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getInstalledPackageInfo',
        {'packageName': packageId.trim()},
      );
      if (raw == null || raw['installed'] != true) {
        return SuiteInstalledAppInfo.notInstalled;
      }
      final rawCode = raw['versionCode'];
      final int code = rawCode is int
          ? rawCode
          : int.tryParse(rawCode?.toString() ?? '') ?? 0;
      return SuiteInstalledAppInfo(
        isInstalled: true,
        versionName: (raw['versionName'] ?? '').toString().trim(),
        versionCode: code,
      );
    } catch (_) {
      return SuiteInstalledAppInfo.notInstalled;
    }
  }

  /// Launches a sibling Ibadia module using the strict fallback chain:
  ///   Target standalone APK -> Full Ibadia APK -> Web PWA URL.
  Future<SuiteLaunchTarget> launchModule(
    AppFlavor target, {
    String? text,
    String? lang,
    String? noteId,
  }) async {
    final targetSpec = AppFlavorConfig.specFor(target);
    final query = <String, String>{
      if (text != null && text.trim().isNotEmpty) 'text': text,
      if (lang != null && lang.trim().isNotEmpty) 'lang': lang,
      if (noteId != null && noteId.trim().isNotEmpty) 'noteId': noteId,
    };
    final webUrl = targetSpec.webUrlWithQuery(query);
    final deepUri = targetSpec.deepLinkUri(query: query);

    if (kIsWeb) {
      final ok = WebPlatformBridge.instance.openExternalUrl(webUrl);
      return ok ? SuiteLaunchTarget.webPwa : SuiteLaunchTarget.failed;
    }

    if (isNativeAndroid) {
      final fullSpec = AppFlavorConfig.specFor(AppFlavor.full);
      final isSelfFull = AppFlavorConfig.active == AppFlavor.full;

      try {
        final rawResult = await _channel.invokeMethod<String>(
          'launchSuiteTarget',
          {
            'targetPackage': targetSpec.androidPackageId,
            'fullPackage': isSelfFull ? '' : fullSpec.androidPackageId,
            'deepLinkUri': deepUri,
            'fallbackWebUrl': webUrl,
            'module': targetSpec.subpath.isEmpty ? 'home' : targetSpec.subpath,
            'text': text ?? '',
            'lang': lang ?? '',
            'noteId': noteId ?? '',
          },
        );
        switch (rawResult) {
          case 'standalone':
            return SuiteLaunchTarget.standaloneApk;
          case 'full':
            return SuiteLaunchTarget.fullIbadiaApk;
          case 'web':
            return SuiteLaunchTarget.webPwa;
          default:
            return SuiteLaunchTarget.failed;
        }
      } catch (_) {
        final ok = await AndroidUpdaterBridge.instance.openExternalUrl(webUrl);
        return ok ? SuiteLaunchTarget.webPwa : SuiteLaunchTarget.failed;
      }
    }

    return SuiteLaunchTarget.failed;
  }
}
