import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/config/app_flavor.dart';
import '../providers/quran_providers.dart';
import '../providers/tv_annotation_provider.dart';
import '../providers/update_provider.dart';
import '../services/hive_db.dart';
import '../services/web_platform_bridge.dart';
import 'tv_annotation_overlay.dart';
import 'tv_mode_widgets.dart';

/// Shared startup bootstrapper used by standalone flavor entrypoints.
/// Initializes the exact same Hive boxes and keys as the full Ibadia app so
/// same-domain Web PWAs share data automatically.
Future<void> initIbadiaFlavorBinding(AppFlavor flavor) async {
  WidgetsFlutterBinding.ensureInitialized();
  AppFlavorConfig.active = flavor;
  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  } catch (_) {}
  await HiveDb.instance.ensureInitialized();
}

/// Shared MaterialApp shell for standalone Ibadia flavors.
/// Uses the EXACT original Ibadia emerald theme (#065F46), light/sepia/dark
/// surfaces, localization, TV mode, edge-to-edge overlays, splash dismissal,
/// and per-flavor silent update check.
class IbadiaFlavorApp extends ConsumerStatefulWidget {
  final AppFlavor flavor;
  final Widget home;

  const IbadiaFlavorApp({
    super.key,
    required this.flavor,
    required this.home,
  });

  @override
  ConsumerState<IbadiaFlavorApp> createState() => _IbadiaFlavorAppState();
}

class _IbadiaFlavorAppState extends ConsumerState<IbadiaFlavorApp> {
  static const List<String> _uiFontFallback = [
    'NotoSansMalayalam',
    'NotoSansArabic',
    'Amiri',
    'sans-serif',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(updateProvider.notifier).checkForUpdates(silent: true);
    });
  }

  ThemeData _buildLightTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppBranding.primaryEmerald,
      brightness: Brightness.light,
      primary: AppBranding.primaryEmerald,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppBranding.lightCanvas,
      fontFamily: 'PlusJakartaSans',
      fontFamilyFallback: _uiFontFallback,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppBranding.headerEmerald,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
      ),
    );
  }

  ThemeData _buildSepiaTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppBranding.headerEmerald,
      brightness: Brightness.light,
      primary: AppBranding.headerEmerald,
      surface: AppBranding.sepiaCard,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppBranding.sepiaCanvas,
      fontFamily: 'PlusJakartaSans',
      fontFamilyFallback: _uiFontFallback,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppBranding.headerEmerald,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
      ),
    );
  }

  ThemeData _buildDarkTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF10B981),
      brightness: Brightness.dark,
      primary: const Color(0xFF10B981),
      surface: AppBranding.darkCard,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppBranding.darkCanvas,
      fontFamily: 'PlusJakartaSans',
      fontFamilyFallback: _uiFontFallback,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppBranding.darkEmerald,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = AppFlavorConfig.specFor(widget.flavor);
    final (themeModeKey, appLang, tvModeEnabled, tvFontScale) = ref.watch(
      settingsProvider.select(
        (s) => (s.themeMode, s.appLanguage, s.tvModeEnabled, s.tvFontScale),
      ),
    );
    ref.listen<bool>(
      settingsProvider.select((s) => s.tvModeEnabled),
      (prev, next) {
        if (prev != next) {
          applyTvModePlatformState(next);
          if (!next) {
            ref.read(tvAnnotationProvider.notifier).resetAll();
          }
        }
      },
    );
    if (tvModeEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        applyTvModePlatformState(true);
      });
    }

    final bool isDarkTheme = themeModeKey == 'dark';
    final bool isSepiaTheme = themeModeKey == 'sepia';
    final String browserThemeHex = isDarkTheme ? '#064E3B' : '#065F46';

    WidgetsBinding.instance.addPostFrameCallback((_) {
      WebPlatformBridge.instance.dismissWebSplash();
      WebPlatformBridge.instance.syncBrowserTheme(
        browserThemeHex,
        isDark: isDarkTheme,
      );
    });

    final SystemUiOverlayStyle overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: AppBranding.cardColor(
        isDark: isDarkTheme,
        isSepia: isSepiaTheme,
      ),
      systemNavigationBarIconBrightness:
          isDarkTheme ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: AppBranding.cardBorderColor(
        isDark: isDarkTheme,
        isSepia: isSepiaTheme,
      ),
    );

    final ThemeData activeLightTheme =
        isSepiaTheme ? _buildSepiaTheme() : _buildLightTheme();
    final ThemeMode materialThemeMode =
        isDarkTheme ? ThemeMode.dark : ThemeMode.light;

    final Locale activeLocale;
    switch (appLang) {
      case 'ml':
        activeLocale = const Locale('ml');
        break;
      case 'ar':
        activeLocale = const Locale('ar');
        break;
      default:
        activeLocale = const Locale('en');
        break;
    }

    return MaterialApp(
      title: spec.displayName,
      debugShowCheckedModeBanner: false,
      theme: activeLightTheme,
      darkTheme: _buildDarkTheme(),
      themeMode: materialThemeMode,
      locale: activeLocale,
      supportedLocales: const [
        Locale('en'),
        Locale('ml'),
        Locale('ar'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (ctx, child) {
        final mq = MediaQuery.of(ctx);
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlayStyle,
          child: MediaQuery(
            data: mq.copyWith(
              textScaler: TextScaler.linear(tvFontScale.clamp(0.85, 2.2)),
            ),
            child: TvAnnotationOverlay(
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        );
      },
      home: widget.home,
    );
  }
}
