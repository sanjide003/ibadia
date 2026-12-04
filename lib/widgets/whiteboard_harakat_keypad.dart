import 'package:flutter/material.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../services/arabi_malayalam_engine.dart';
import '../services/arabic_harakat_helper.dart';
import '../services/digital_ink_types.dart';

typedef _KeyDef = ({String label, String value, bool isCombining});

class WhiteboardHarakatKeypad extends StatefulWidget {
  final AppStrings strings;
  final WhiteboardLanguage language;
  final bool isExpanded;
  final bool isDarkUi;
  final String activeLineText;
  final int cursorClusterIndex;
  final VoidCallback onToggleExpand;
  final ValueChanged<int> onSelectCluster;
  final ValueChanged<String> onTapHarakat;
  final ValueChanged<String> onTapLetter;
  final VoidCallback onClearClusterHarakat;
  final VoidCallback onMovePrevCluster;
  final VoidCallback onMoveNextCluster;
  final VoidCallback onBackspace;
  final VoidCallback onClose;
  final TextStyle Function(double fontSize, Color color) arabicStyle;
  final TextStyle Function(double fontSize, Color color) arabiMalayalamStyle;

  const WhiteboardHarakatKeypad({
    super.key,
    required this.strings,
    required this.language,
    required this.isExpanded,
    required this.isDarkUi,
    required this.activeLineText,
    required this.cursorClusterIndex,
    required this.onToggleExpand,
    required this.onSelectCluster,
    required this.onTapHarakat,
    required this.onTapLetter,
    required this.onClearClusterHarakat,
    required this.onMovePrevCluster,
    required this.onMoveNextCluster,
    required this.onBackspace,
    required this.onClose,
    required this.arabicStyle,
    required this.arabiMalayalamStyle,
  });

  static const List<_KeyDef> _arabicHarakatKeys = [
    (label: 'ـَ', value: ArabicHarakatHelper.fatha, isCombining: true),
    (label: 'ـِ', value: ArabicHarakatHelper.kasra, isCombining: true),
    (label: 'ـُ', value: ArabicHarakatHelper.damma, isCombining: true),
    (label: 'ـْ', value: ArabicHarakatHelper.sukun, isCombining: true),
    (label: 'ـّ', value: ArabicHarakatHelper.shadda, isCombining: true),
    (label: 'ـً', value: ArabicHarakatHelper.fathatan, isCombining: true),
    (label: 'ـٍ', value: ArabicHarakatHelper.kasratan, isCombining: true),
    (label: 'ـٌ', value: ArabicHarakatHelper.dammatan, isCombining: true),
    (label: 'ـۡ', value: ArabicHarakatHelper.quranSukun, isCombining: true),
    (label: 'ـٰ', value: ArabicHarakatHelper.superscriptAlif, isCombining: true),
    (label: 'ـٓ', value: ArabicHarakatHelper.maddah, isCombining: true),
    (label: 'ـٔ', value: ArabicHarakatHelper.hamzaAbove, isCombining: true),
    (label: 'ـٕ', value: ArabicHarakatHelper.hamzaBelow, isCombining: true),
  ];

  static const List<_KeyDef> _compactArabiMalHarakatKeys = [
    ..._arabicHarakatKeys,
    (label: 'ـٚ', value: ArabicHarakatHelper.smallVAbove, isCombining: true),
    (
      label: 'ـٛ',
      value: ArabicHarakatHelper.invertedSmallVAbove,
      isCombining: true,
    ),
    (label: 'ـٗ', value: ArabicHarakatHelper.invertedDamma, isCombining: true),
    (label: 'ـ٘', value: ArabicHarakatHelper.noonGhunnaMark, isCombining: true),
    (
      label: 'ـࣣ',
      value: ArabicHarakatHelper.subscriptAlifArabiMal,
      isCombining: true,
    ),
  ];

  static const List<String> _compactArabiMalExtraLetters = [
    'پ',
    'پھ',
    'چ',
    'چھ',
    'ج',
    'جھ',
    'ڿ',
    'ڇ',
    'گ',
    'گھ',
    'ک',
    'کھ',
    'ڊ',
    'ڊھ',
    'ڗ',
    'ڗھ',
    'ت',
    'تھ',
    'د',
    'دھ',
    'ڹ',
    'ڔ',
    'ۺ',
    'ض',
    'ه',
    'ژ',
    'ے',
    'ڠ',
    'ۼ',
    'ࢦ',
    'ڤ',
  ];

  // Exact 7 Aksharamala consonant rows (RTL order inside each row)
  static const List<List<String>> _screenshotConsonantRows = [
    ['ک', 'کھ', 'گ', 'گھ', 'غ'],
    ['چ', 'چھ', 'ج', 'جھ', 'ڿ'],
    ['ڊ', 'ڊھ', 'ڗ', 'ڗھ', 'ڹ'],
    ['ت', 'تھ', 'د', 'دھ', 'ن'],
    ['پ', 'پھ', 'ب', 'بھ', 'م'],
    ['ي', 'ڔ', 'ل', 'و', 'ش'],
    ['ۺ', 'س', 'ه', 'ض', 'ژ', 'ر'],
  ];

  @override
  State<WhiteboardHarakatKeypad> createState() =>
      _WhiteboardHarakatKeypadState();
}

class _WhiteboardHarakatKeypadState extends State<WhiteboardHarakatKeypad> {
  bool _arabicLayer = false;

  AppStrings get strings => widget.strings;
  WhiteboardLanguage get language => widget.language;
  bool get isExpanded => widget.isExpanded;
  bool get isDarkUi => widget.isDarkUi;
  String get activeLineText => widget.activeLineText;
  int get cursorClusterIndex => widget.cursorClusterIndex;
  VoidCallback get onToggleExpand => widget.onToggleExpand;
  ValueChanged<int> get onSelectCluster => widget.onSelectCluster;
  ValueChanged<String> get onTapHarakat => widget.onTapHarakat;
  ValueChanged<String> get onTapLetter => widget.onTapLetter;
  VoidCallback get onClearClusterHarakat => widget.onClearClusterHarakat;
  VoidCallback get onMovePrevCluster => widget.onMovePrevCluster;
  VoidCallback get onMoveNextCluster => widget.onMoveNextCluster;
  VoidCallback get onBackspace => widget.onBackspace;
  VoidCallback get onClose => widget.onClose;
  TextStyle Function(double fontSize, Color color) get arabicStyle =>
      widget.arabicStyle;
  TextStyle Function(double fontSize, Color color) get arabiMalayalamStyle =>
      widget.arabiMalayalamStyle;

  static const List<_KeyDef> _arabicHarakatKeys =
      WhiteboardHarakatKeypad._arabicHarakatKeys;
  static const List<_KeyDef> _compactArabiMalHarakatKeys =
      WhiteboardHarakatKeypad._compactArabiMalHarakatKeys;
  static const List<String> _compactArabiMalExtraLetters =
      WhiteboardHarakatKeypad._compactArabiMalExtraLetters;
  static const List<List<String>> _screenshotConsonantRows =
      WhiteboardHarakatKeypad._screenshotConsonantRows;

  static const List<String> _ponnaniExtendedExtrasRow = [
    'ڠ',
    'ۼ',
    'ࢦ',
    'ڤ',
    'ء',
    'ـ٘',
    'ـࣣ',
  ];

  static const List<_KeyDef> _leftSideColumnMarks = [
    (
      label: '◌ٛ',
      value: ArabicHarakatHelper.invertedSmallVAbove,
      isCombining: true,
    ),
    (
      label: '◌ٗ',
      value: ArabicHarakatHelper.invertedDamma,
      isCombining: true,
    ),
    (
      label: '◌ٰ',
      value: ArabicHarakatHelper.superscriptAlif,
      isCombining: true,
    ),
    (label: '◌ٓ', value: ArabicHarakatHelper.maddah, isCombining: true),
    (label: '◌ٚ', value: ArabicHarakatHelper.smallVAbove, isCombining: true),
    (label: '-', value: '-', isCombining: false),
    (label: 'ے', value: 'ے', isCombining: false),
  ];

  // Bottom row (RTL order): ك ، ؟ . ٠ ١ ٢ ٣ ٤ ٥ ٦ ٧ ٨ ٩
  static const List<String> _bottomPunctAndDigits = [
    'ك',
    '،',
    '؟',
    '.',
    '٠',
    '١',
    '٢',
    '٣',
    '٤',
    '٥',
    '٦',
    '٧',
    '٨',
    '٩',
  ];

  @override
  Widget build(BuildContext context) {
    // Strictly hidden for Malayalam and English
    if (!language.isRtl) {
      return const SizedBox.shrink();
    }

    final cs = Theme.of(context).colorScheme;
    final bool isArabiMalayalam =
        language == WhiteboardLanguage.arabiMalayalam;
    final Color panelBg = isDarkUi
        ? const Color(0xFF151C19)
        : (isArabiMalayalam
            ? const Color(0xFFFFF5DF)
            : const Color(0xFFF6FBF8));
    final Color borderColor = isArabiMalayalam
        ? const Color(0xFFD9B26F).withValues(alpha: isDarkUi ? 0.45 : 0.72)
        : cs.outlineVariant.withValues(alpha: 0.65);

    final clusters = ArabicHarakatHelper.splitIntoClusters(activeLineText);
    final int safeCursor = clusters.isEmpty
        ? 0
        : cursorClusterIndex.clamp(0, clusters.length - 1);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: panelBg,
        border: Border(bottom: BorderSide(color: borderColor, width: 1.1)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 5, 8, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Panel Top Control Row
            Row(
              children: [
                Icon(
                  isArabiMalayalam
                      ? Icons.keyboard_alt_rounded
                      : Icons.spellcheck_rounded,
                  size: 15,
                  color: cs.primary,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    isArabiMalayalam
                        ? strings.whiteboardArabiMalayalamPadLabel
                        : strings.whiteboardHarakatPadLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                if (clusters.isNotEmpty) ...[
                  _MiniToolButton(
                    icon: Icons.chevron_left_rounded,
                    tooltip: '<',
                    color: cs.onSurface,
                    onTap: onMoveNextCluster,
                  ),
                  _MiniToolButton(
                    icon: Icons.chevron_right_rounded,
                    tooltip: '>',
                    color: cs.onSurface,
                    onTap: onMovePrevCluster,
                  ),
                  _MiniToolButton(
                    icon: Icons.format_clear_rounded,
                    tooltip: strings.whiteboardClearHarakatLabel,
                    color: cs.primary,
                    onTap: onClearClusterHarakat,
                  ),
                ],
                _MiniToolButton(
                  icon: Icons.space_bar_rounded,
                  tooltip: 'Space',
                  color: cs.onSurface,
                  onTap: () => onTapLetter(' '),
                ),
                _MiniToolButton(
                  icon: Icons.backspace_outlined,
                  tooltip: strings.whiteboardBackspaceLabel,
                  color: const Color(0xFFDC2626),
                  onTap: onBackspace,
                ),
                if (isArabiMalayalam) ...[
                  const SizedBox(width: 2),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _arabicLayer = !_arabicLayer),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _arabicLayer
                            ? AppBranding.accentGold.withValues(alpha: 0.22)
                            : cs.surfaceContainerHighest.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _arabicLayer
                              ? AppBranding.accentGold
                              : cs.outlineVariant.withValues(alpha: 0.65),
                        ),
                      ),
                      child: Text(
                        _arabicLayer ? 'عربي-مل' : 'عربي',
                        style: arabiMalayalamStyle(11.5, cs.onSurface),
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: onToggleExpand,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: cs.primary.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isExpanded
                                ? strings.whiteboardCollapsePadLabel
                                : strings.whiteboardExpandPadLabel,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: cs.primary,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            isExpanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 15,
                            color: cs.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                _MiniToolButton(
                  icon: Icons.close_rounded,
                  tooltip: strings.closeLabel,
                  color: cs.onSurfaceVariant,
                  onTap: onClose,
                ),
              ],
            ),

            // Interactive RTL Word Harakat Letter-Cursor Editor
            if (clusters.isNotEmpty) ...[
              const SizedBox(height: 4),
              _buildWordClusterStrip(clusters, safeCursor, cs),
            ],

            const SizedBox(height: 5),

            // ARABIC-ONLY MODE: Pure Harakat Strip (NO Arabi-Malayalam letters!)
            if (!isArabiMalayalam)
              _buildKeyRowScrollable(
                _arabicHarakatKeys,
                arabicStyle,
                cs,
              )
            // ARABI-MALAYALAM COMPACT MODE
            else if (!isExpanded) ...[
              _buildKeyRowScrollable(
                _arabicLayer
                    ? [
                        for (final m
                            in ArabiMalayalamEngine.layer2TanweenAndMarks)
                          (label: m.label, value: m.value, isCombining: true),
                        ..._arabicHarakatKeys,
                      ]
                    : _compactArabiMalHarakatKeys,
                arabiMalayalamStyle,
                cs,
              ),
              const SizedBox(height: 4),
              if (_arabicLayer)
                _buildLayer2ArabicScrollable(cs)
              else
                _buildArabiMalLettersScrollable(cs),
            ]
            // ARABI-MALAYALAM FULL EXPANDED GRID (Layer 1 or Layer 2)
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 285),
                child: SingleChildScrollView(
                  child: _arabicLayer
                      ? _buildLayer2ArabicGrid(cs)
                      : _buildFullArabiMalayalamGrid(cs),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildWordClusterStrip(
    List<ArabicGraphemeCluster> clusters,
    int safeCursor,
    ColorScheme cs,
  ) {
    final bool isArabiMal = language == WhiteboardLanguage.arabiMalayalam;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: isDarkUi
            ? Colors.black.withValues(alpha: 0.25)
            : Colors.white.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Tooltip(
            message: strings.whiteboardWordHarakatHint,
            child: Icon(
              Icons.touch_app_rounded,
              size: 14,
              color: cs.primary,
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 0; i < clusters.length; i++)
                      _buildClusterTile(
                        clusters[i],
                        selected: i == safeCursor,
                        isArabiMal: isArabiMal,
                        cs: cs,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClusterTile(
    ArabicGraphemeCluster cluster, {
    required bool selected,
    required bool isArabiMal,
    required ColorScheme cs,
  }) {
    final bool isSpace = cluster.baseText == ' ';
    final style = isArabiMal
        ? arabiMalayalamStyle(20, cs.onSurface)
        : arabicStyle(20, cs.onSurface);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onSelectCluster(cluster.index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          constraints: BoxConstraints(minWidth: isSpace ? 22 : 34, minHeight: 36),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: selected
                ? AppBranding.accentGold.withValues(alpha: 0.26)
                : (cluster.marks.isNotEmpty
                    ? cs.primary.withValues(alpha: 0.08)
                    : cs.surfaceContainerHighest.withValues(alpha: 0.35)),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? AppBranding.accentGold
                  : cs.outlineVariant.withValues(alpha: 0.45),
              width: selected ? 1.8 : 1.0,
            ),
          ),
          child: Text(
            isSpace ? '␣' : cluster.combined,
            textDirection: TextDirection.rtl,
            style: isSpace
                ? TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: cs.onSurfaceVariant,
                  )
                : style,
          ),
        ),
      ),
    );
  }

  Widget _buildKeyRowScrollable(
    List<_KeyDef> keys,
    TextStyle Function(double size, Color color) fontBuilder,
    ColorScheme cs,
  ) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final k in keys)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.5),
                child: _buildTactileKey(
                  label: k.label,
                  style: fontBuilder(20, cs.onSurface),
                  highlightAccent: k.isCombining,
                  onTap: () => k.isCombining
                      ? onTapHarakat(k.value)
                      : onTapLetter(k.value),
                  cs: cs,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildArabiMalLettersScrollable(ColorScheme cs) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final ch in _compactArabiMalExtraLetters)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.5),
                child: _buildTactileKey(
                  label: ch,
                  style: arabiMalayalamStyle(18, cs.primary),
                  onTap: () => onTapLetter(ch),
                  cs: cs,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLayer2ArabicScrollable(ColorScheme cs) {
    final items = <String>[
      ...ArabiMalayalamEngine.layer2ArabicLetters,
      ...ArabiMalayalamEngine.arabicIndicDigits,
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final ch in items)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.5),
                child: _buildTactileKey(
                  label: ch,
                  style: arabiMalayalamStyle(18, cs.primary),
                  onTap: () => onTapLetter(ch),
                  cs: cs,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLayer2ArabicGrid(ColorScheme cs) {
    const letters = ArabiMalayalamEngine.layer2ArabicLetters;
    final rows = <List<String>>[
      letters.sublist(0, 7),
      letters.sublist(7, 14),
      letters.sublist(14),
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (int i = 0;
                  i < ArabiMalayalamEngine.layer2TanweenAndMarks.length;
                  i++) ...[
                if (i > 0) const SizedBox(width: 4),
                _expandedKey(
                  ArabiMalayalamEngine.layer2TanweenAndMarks[i].label,
                  arabiMalayalamStyle(19, cs.primary),
                  () => onTapHarakat(
                    ArabiMalayalamEngine.layer2TanweenAndMarks[i].value,
                  ),
                  cs,
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          for (final row in rows) ...[
            Row(
              children: [
                for (int c = 0; c < row.length; c++) ...[
                  if (c > 0) const SizedBox(width: 3),
                  _expandedKey(
                    row[c],
                    arabiMalayalamStyle(18, cs.onSurface),
                    () => onTapLetter(row[c]),
                    cs,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 3),
          ],
          const SizedBox(height: 2),
          Row(
            children: [
              for (int i = 0;
                  i < ArabiMalayalamEngine.arabicIndicDigits.length;
                  i++) ...[
                if (i > 0) const SizedBox(width: 3),
                _expandedKey(
                  ArabiMalayalamEngine.arabicIndicDigits[i],
                  arabiMalayalamStyle(16, cs.onSurface),
                  () => onTapLetter(ArabiMalayalamEngine.arabicIndicDigits[i]),
                  cs,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFullArabiMalayalamGrid(ColorScheme cs) {
    final Color groupBorder = isDarkUi
        ? const Color(0xFFD9B26F).withValues(alpha: 0.4)
        : const Color(0xFFC59B56);

    Widget boxedGroup(Widget child) => Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: groupBorder, width: 1.0),
          ),
          child: child,
        );

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top Row 1: [ا ى و]  [< ␣ >]  [َ ِ ُ]
          Row(
            children: [
              Expanded(
                flex: 3,
                child: boxedGroup(
                  Row(
                    children: [
                      _expandedKey('و', arabicStyle(18, cs.onSurface),
                          () => onTapLetter('و'), cs),
                      const SizedBox(width: 3),
                      _expandedKey('ى', arabicStyle(18, cs.onSurface),
                          () => onTapLetter('ى'), cs),
                      const SizedBox(width: 3),
                      _expandedKey('ا', arabicStyle(18, cs.onSurface),
                          () => onTapLetter('ا'), cs),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: boxedGroup(
                  Row(
                    children: [
                      _expandedIconKey(
                        Icons.chevron_left_rounded,
                        onMoveNextCluster,
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedIconKey(
                        Icons.space_bar_rounded,
                        () => onTapLetter(' '),
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedIconKey(
                        Icons.chevron_right_rounded,
                        onMovePrevCluster,
                        cs,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: boxedGroup(
                  Row(
                    children: [
                      _expandedKey(
                        'ـُ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.damma),
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedKey(
                        'ـِ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.kasra),
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedKey(
                        'ـَ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.fatha),
                        cs,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),

          // Top Row 2: [ـٕ ء ـٔ]  [ـّ ـْ ـۡ]  [ـٌ ـٍ ـً]
          Row(
            children: [
              Expanded(
                flex: 3,
                child: boxedGroup(
                  Row(
                    children: [
                      _expandedKey(
                        'ـٕ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.hamzaBelow),
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedKey(
                        'ء',
                        arabicStyle(18, cs.onSurface),
                        () => onTapLetter('ء'),
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedKey(
                        'ـٔ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.hamzaAbove),
                        cs,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: boxedGroup(
                  Row(
                    children: [
                      _expandedKey(
                        'ـّ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.shadda),
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedKey(
                        'ـْ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.sukun),
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedKey(
                        'ـۡ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.quranSukun),
                        cs,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: boxedGroup(
                  Row(
                    children: [
                      _expandedKey(
                        'ـٌ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.dammatan),
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedKey(
                        'ـٍ',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.kasratan),
                        cs,
                      ),
                      const SizedBox(width: 3),
                      _expandedKey(
                        'ـً',
                        arabicStyle(19, cs.onSurface),
                        () => onTapHarakat(ArabicHarakatHelper.fathatan),
                        cs,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),

          // Center Body: Left Column (Backspace + Vowel Signs) + Right 7 Consonant Rows (RTL)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left column (from screenshot)
              SizedBox(
                width: 62,
                child: boxedGroup(
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Material(
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(7),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(7),
                          onTap: onBackspace,
                          child: const SizedBox(
                            width: double.infinity,
                            height: 31,
                            child: Icon(
                              Icons.backspace_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      for (final item in _leftSideColumnMarks) ...[
                        const SizedBox(height: 3),
                        _fullWidthKey(
                          item.label,
                          arabiMalayalamStyle(17, cs.onSurface),
                          () => item.isCombining
                              ? onTapHarakat(item.value)
                              : onTapLetter(item.value),
                          cs,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 5),

              // Right 7 Arabi-Malayalam Consonant & Aspirate Rows (RTL)
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int r = 0; r < _screenshotConsonantRows.length; r++) ...[
                      boxedGroup(
                        Directionality(
                          textDirection: TextDirection.rtl,
                          child: Row(
                            children: [
                              for (int c = 0;
                                  c < _screenshotConsonantRows[r].length;
                                  c++) ...[
                                if (c > 0) const SizedBox(width: 3),
                                _expandedKey(
                                  _screenshotConsonantRows[r][c],
                                  arabiMalayalamStyle(17, cs.onSurface),
                                  () => onTapLetter(
                                    _screenshotConsonantRows[r][c],
                                  ),
                                  cs,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (r < _screenshotConsonantRows.length - 1)
                        const SizedBox(height: 3),
                    ],
                    const SizedBox(height: 3),
                    boxedGroup(
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Row(
                          children: [
                            for (int c = 0;
                                c < _ponnaniExtendedExtrasRow.length;
                                c++) ...[
                              if (c > 0) const SizedBox(width: 3),
                              _expandedKey(
                                _ponnaniExtendedExtrasRow[c],
                                arabiMalayalamStyle(16, cs.primary),
                                () {
                                  final v = _ponnaniExtendedExtrasRow[c];
                                  if (v == 'ـ٘') {
                                    onTapHarakat(
                                      ArabicHarakatHelper.noonGhunnaMark,
                                    );
                                  } else if (v == 'ـࣣ') {
                                    onTapHarakat(
                                      ArabicHarakatHelper.subscriptAlifArabiMal,
                                    );
                                  } else {
                                    onTapLetter(v);
                                  }
                                },
                                cs,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),

          // Bottom Row (RTL): ك ، ؟ . ٠ ١ ٢ ٣ ٤ ٥ ٦ ٧ ٨ ٩
          boxedGroup(
            Directionality(
              textDirection: TextDirection.rtl,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final sym in _bottomPunctAndDigits)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: _buildTactileKey(
                          label: sym,
                          minWidth: 30,
                          height: 30,
                          style: arabiMalayalamStyle(15.5, cs.onSurface),
                          onTap: () => onTapLetter(sym),
                          cs: cs,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTactileKey({
    required String label,
    required TextStyle style,
    required VoidCallback onTap,
    required ColorScheme cs,
    double minWidth = 34,
    double height = 34,
    bool highlightAccent = false,
  }) {
    final Color keyBg = isDarkUi
        ? const Color(0xFF232C28)
        : (highlightAccent
            ? const Color(0xFFE5ECE8)
            : const Color(0xFFDADCD9));
    return Material(
      color: keyBg,
      borderRadius: BorderRadius.circular(7),
      elevation: 0.8,
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(
            minWidth: minWidth,
            minHeight: height,
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          child: Text(label, style: style),
        ),
      ),
    );
  }

  Widget _expandedKey(
    String label,
    TextStyle style,
    VoidCallback onTap,
    ColorScheme cs,
  ) {
    final Color keyBg =
        isDarkUi ? const Color(0xFF232C28) : const Color(0xFFDADCD9);
    return Expanded(
      child: Material(
        color: keyBg,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onTap,
          child: Container(
            height: 31,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, style: style),
            ),
          ),
        ),
      ),
    );
  }

  Widget _expandedIconKey(
    IconData icon,
    VoidCallback onTap,
    ColorScheme cs,
  ) {
    final Color keyBg =
        isDarkUi ? const Color(0xFF232C28) : const Color(0xFFDADCD9);
    return Expanded(
      child: Material(
        color: keyBg,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onTap,
          child: SizedBox(
            height: 31,
            child: Icon(icon, size: 17, color: cs.onSurface),
          ),
        ),
      ),
    );
  }

  Widget _fullWidthKey(
    String label,
    TextStyle style,
    VoidCallback onTap,
    ColorScheme cs,
  ) {
    final Color keyBg =
        isDarkUi ? const Color(0xFF232C28) : const Color(0xFFDADCD9);
    return Material(
      color: keyBg,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          height: 31.0,
          alignment: Alignment.center,
          child: Text(label, style: style),
        ),
      ),
    );
  }
}

class _MiniToolButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _MiniToolButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(icon, size: 16, color: color),
        ),
      ),
    );
  }
}
