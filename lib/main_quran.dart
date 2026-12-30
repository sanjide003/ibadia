import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_flavor.dart';
import 'screens/quran_standalone_screen.dart';
import 'widgets/ibadia_app_shell.dart';

Future<void> main() async {
  await initIbadiaFlavorBinding(AppFlavor.quran);
  runApp(
    const ProviderScope(
      child: IbadiaFlavorApp(
        flavor: AppFlavor.quran,
        home: QuranStandaloneScreen(),
      ),
    ),
  );
}
