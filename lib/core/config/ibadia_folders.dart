/// Canonical module export subfolders under `Download/Ibadia/` shared across
/// the main **Ibadia** app and every standalone Ibadia suite app.
class IbadiaFolders {
  IbadiaFolders._();

  static const String rootName = 'Ibadia';
  static const String rootDisplay = 'Download/Ibadia';

  static const String whiteboard = 'Whiteboard';
  static const String anyfile = 'AnyFile';
  static const String quran = 'Quran';
  static const String tajweed = 'Tajweed';
  static const String arabiMalayalam = 'Arabi-Malayalam';
  static const String islamic = 'Islamic';

  /// Returns a human-readable destination path like `Download/Ibadia/Whiteboard`.
  static String displayPath([String? subfolder]) {
    final clean = (subfolder ?? '').trim().replaceAll('\\', '/');
    if (clean.isEmpty) return rootDisplay;
    final parts = clean
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && s != '.' && s != '..')
        .toList();
    if (parts.isEmpty) return rootDisplay;
    return '$rootDisplay/${parts.join('/')}';
  }

  /// Combines a canonical module folder with an optional deck/item child folder,
  /// e.g. `IbadiaFolders.nested(IbadiaFolders.anyfile, 'My_Deck')`.
  static String nested(String module, [String? child]) {
    final m = module.trim().replaceAll('\\', '/');
    final c = (child ?? '').trim().replaceAll('\\', '/');
    if (c.isEmpty) return m;
    return '$m/$c';
  }
}
