import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../providers/quran_providers.dart';
import '../providers/update_provider.dart';
import '../widgets/standalone_apps_sheet.dart';
import '../widgets/tv_mode_widgets.dart';
import '../widgets/web_pwa_widgets.dart';
import 'arabi_malayalam_screen.dart';
import 'settings_screen.dart';

/// Complete standalone wrapper for Ibadia Arabi-Malayalam matching the exact
/// original Ibadia emerald header, logo, font/TV controls, App Suite icon,
/// Settings drawer, and per-app updater.
class ArabiMalayalamStandaloneScreen extends ConsumerWidget {
  const ArabiMalayalamStandaloneScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final updateState = ref.watch(updateProvider);
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSepia = settings.themeMode == 'sepia';
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final canvasBg = AppBranding.canvasColor(isDark: isDark, isSepia: isSepia);

    return Directionality(
      textDirection: t.textDirection,
      child: Scaffold(
        backgroundColor: canvasBg,
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: settings.tvModeEnabled ? 10 : 12,
          backgroundColor: headerBg,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          scrolledUnderElevation: 0,
          elevation: 0,
          title: settings.tvModeEnabled
              ? Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.28),
                          width: 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        AppBranding.logoAsset,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 9),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 190),
                      child: Text(
                        t.actionArabiMalayalam,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Builder(
                          builder: (drawerCtx) => TvHeaderControlsInline(
                            onOpenSettings: () =>
                                Scaffold.of(drawerCtx).openEndDrawer(),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.28),
                          width: 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        AppBranding.logoAsset,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        t.actionArabiMalayalam,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: MediaQuery.sizeOf(context).width < 380
                              ? 16.5
                              : 18.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
          actions: settings.tvModeEnabled
              ? const [SizedBox.shrink()]
              : [
                  const AppBarFontSizeControls(),
                  const TvModeActionButton(),
                  const AppSuiteHeaderButton(),
                  Builder(
                    builder: (drawerCtx) => IconButton(
                      tooltip: t.settings,
                      icon: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          const Icon(
                            Icons.settings_rounded,
                            color: Colors.white,
                          ),
                          if (updateState.updateAvailable)
                            Positioned(
                              right: -2,
                              top: -2,
                              child: Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: AppBranding.accentGold,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: headerBg,
                                    width: 1.5,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      onPressed: () =>
                          Scaffold.of(drawerCtx).openEndDrawer(),
                    ),
                  ),
                ],
        ),
        endDrawer: const CompactSettingsDrawer(
          scope: SettingsScope.standalone,
        ),
        body: Column(
          children: [
            OfflineStatusBanner(strings: t),
            const Expanded(child: ArabiMalayalamScreen()),
          ],
        ),
      ),
    );
  }
}
