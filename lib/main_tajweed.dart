import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_flavor.dart';
import 'screens/tajweed_screens.dart';
import 'widgets/ibadia_app_shell.dart';

Future<void> main() async {
  await initIbadiaFlavorBinding(AppFlavor.tajweed);
  runApp(
    const ProviderScope(
      child: IbadiaFlavorApp(
        flavor: AppFlavor.tajweed,
        home: TajweedHubScreen(),
      ),
    ),
  );
}
