import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/arabi_malayalam_engine.dart';

class ArabiMalayalamKeyboard extends StatefulWidget {
  final bool isDarkUi;
  final ValueChanged<String> onTapDiacritic;
  final ValueChanged<String> onTapText;
  final VoidCallback onBackspace;
  final VoidCallback onSpace;
  final VoidCallback onEnter;

  const ArabiMalayalamKeyboard({
    super.key,
    required this.isDarkUi,
    required this.onTapDiacritic,
    required this.onTapText,
    required this.onBackspace,
    required this.onSpace,
    required this.onEnter,
  });

  @override
  State<ArabiMalayalamKeyboard> createState() => _ArabiMalayalamKeyboardState();
}

class _ArabiMalayalamKeyboardState extends State<ArabiMalayalamKeyboard> {
  bool _arabicLayer = false;

  TextStyle _keyTextStyle(
    double fontSize,
    Color color, {
    FontWeight weight = FontWeight.w700,
  }) {
    return GoogleFonts.notoNaskhArabic(
      fontSize: fontSize,
      fontWeight: weight,
      height: 1.35,
      color: color,
    ).copyWith(
      fontFamilyFallback: const ['Scheherazade New', 'Noto Sans Arabic'],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final Color panelBg = widget.isDarkUi
        ? const Color(0xFF131B18)
        : const Color(0xFFF3F7F4);
    final Color borderColor = widget.isDarkUi
        ? const Color(0xFF24332C)
        : const Color(0xFFD5E3DA);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: panelBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.1),
      ),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_arabicLayer) ...[
              // Top Diacritics & Vowel Letters Bar
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final k in ArabiMalayalamEngine.layer1DiacriticBar)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2.5),
                        child: _buildKeycap(
                          label: k.label,
                          cs: cs,
                          isAccent: k.isDiacritic,
                          minWidth: 38,
                          height: 40,
                          fontSize: 20,
                          onTap: () => k.isDiacritic
                              ? widget.onTapDiacritic(k.value)
                              : widget.onTapText(k.value),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // 7 Consonant Rows (RTL, matching Malayalam Aksharamala order)
              for (int r = 0;
                  r < ArabiMalayalamEngine.layer1ConsonantRows.length;
                  r++) ...[
                Row(
                  children: [
                    for (int c = 0;
                        c < ArabiMalayalamEngine.layer1ConsonantRows[r].length;
                        c++) ...[
                      if (c > 0) const SizedBox(width: 4),
                      Expanded(
                        child: _buildKeycap(
                          label: ArabiMalayalamEngine.layer1ConsonantRows[r][c],
                          cs: cs,
                          height: 42,
                          fontSize: 19,
                          onTap: () => widget.onTapText(
                            ArabiMalayalamEngine.layer1ConsonantRows[r][c],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (r < ArabiMalayalamEngine.layer1ConsonantRows.length - 1)
                  const SizedBox(height: 5),
              ],
            ] else ...[
              // Layer 2: Original Arabic Letters, Tanween & Numerals
              Wrap(
                spacing: 4,
                runSpacing: 5,
                alignment: WrapAlignment.center,
                children: [
                  for (final ch in ArabiMalayalamEngine.layer2ArabicLetters)
                    _buildKeycap(
                      label: ch,
                      cs: cs,
                      minWidth: 42,
                      height: 40,
                      fontSize: 18,
                      onTap: () => widget.onTapText(ch),
                    ),
                ],
              ),
              const SizedBox(height: 8),

              // Tanween & Marks row
              Row(
                children: [
                  for (int i = 0;
                      i < ArabiMalayalamEngine.layer2TanweenAndMarks.length;
                      i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: _buildKeycap(
                        label: ArabiMalayalamEngine.layer2TanweenAndMarks[i].label,
                        cs: cs,
                        isAccent: true,
                        height: 40,
                        fontSize: 20,
                        onTap: () => widget.onTapDiacritic(
                          ArabiMalayalamEngine.layer2TanweenAndMarks[i].value,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),

              // Arabic-Indic Numerals (٠-٩)
              Row(
                children: [
                  for (int i = 0;
                      i < ArabiMalayalamEngine.arabicIndicDigits.length;
                      i++) ...[
                    if (i > 0) const SizedBox(width: 3),
                    Expanded(
                      child: _buildKeycap(
                        label: ArabiMalayalamEngine.arabicIndicDigits[i],
                        cs: cs,
                        height: 38,
                        fontSize: 17,
                        onTap: () => widget.onTapText(
                          ArabiMalayalamEngine.arabicIndicDigits[i],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],

            const SizedBox(height: 8),

            // Bottom Action Row: [عربي / عربي-مليالم] | ، | Space | ؟ | Backspace | Enter
            Row(
              children: [
                _buildActionKey(
                  label: _arabicLayer ? 'عربي-مل' : 'عربي',
                  cs: cs,
                  bgColor: cs.primary,
                  fgColor: Colors.white,
                  minWidth: 68,
                  onTap: () => setState(() => _arabicLayer = !_arabicLayer),
                ),
                const SizedBox(width: 4),
                _buildKeycap(
                  label: '،',
                  cs: cs,
                  minWidth: 36,
                  height: 42,
                  fontSize: 18,
                  onTap: () => widget.onTapText('،'),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _buildActionKey(
                    label: 'Space',
                    icon: Icons.space_bar_rounded,
                    cs: cs,
                    bgColor: widget.isDarkUi
                        ? const Color(0xFF1F2B25)
                        : Colors.white,
                    fgColor: cs.onSurface,
                    onTap: widget.onSpace,
                  ),
                ),
                const SizedBox(width: 4),
                _buildKeycap(
                  label: '؟',
                  cs: cs,
                  minWidth: 36,
                  height: 42,
                  fontSize: 18,
                  onTap: () => widget.onTapText('؟'),
                ),
                const SizedBox(width: 4),
                _buildActionKey(
                  icon: Icons.backspace_outlined,
                  cs: cs,
                  bgColor: const Color(0xFFDC2626).withValues(alpha: 0.14),
                  fgColor: const Color(0xFFDC2626),
                  minWidth: 46,
                  onTap: widget.onBackspace,
                ),
                const SizedBox(width: 4),
                _buildActionKey(
                  icon: Icons.keyboard_return_rounded,
                  cs: cs,
                  bgColor: cs.primary.withValues(alpha: 0.14),
                  fgColor: cs.primary,
                  minWidth: 46,
                  onTap: widget.onEnter,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeycap({
    required String label,
    required ColorScheme cs,
    required VoidCallback onTap,
    double? minWidth,
    double height = 42,
    double fontSize = 19,
    bool isAccent = false,
  }) {
    final Color keyBg = widget.isDarkUi
        ? (isAccent ? const Color(0xFF1A2B24) : const Color(0xFF1F2824))
        : (isAccent ? const Color(0xFFE6F4ED) : Colors.white);
    final Color keyBorder = widget.isDarkUi
        ? const Color(0xFF2C3A33)
        : (isAccent ? const Color(0xFFB7DEC8) : const Color(0xFFDCE5DF));
    final Color fgColor = isAccent ? cs.primary : cs.onSurface;

    return Material(
      color: keyBg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(
            minWidth: minWidth ?? 0,
            minHeight: height,
          ),
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: keyBorder, width: 1),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              textDirection: TextDirection.rtl,
              style: _keyTextStyle(fontSize, fgColor),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionKey({
    String? label,
    IconData? icon,
    required ColorScheme cs,
    required Color bgColor,
    required Color fgColor,
    required VoidCallback onTap,
    double? minWidth,
  }) {
    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(
            minWidth: minWidth ?? 0,
            minHeight: 42,
          ),
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: fgColor.withValues(alpha: 0.22),
              width: 1,
            ),
          ),
          alignment: Alignment.center,
          child: label != null && icon == null
              ? Text(
                  label,
                  maxLines: 1,
                  style: _keyTextStyle(14, fgColor, weight: FontWeight.w800),
                )
              : Icon(icon, size: 19, color: fgColor),
        ),
      ),
    );
  }
}
