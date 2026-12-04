import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/arabi_malayalam_engine.dart';
import '../services/digital_ink_types.dart';
import '../services/export_service.dart';
import '../widgets/arabi_malayalam_keyboard.dart';
import '../widgets/tv_mode_widgets.dart';
import 'whiteboard_screen.dart';

class ArabiMalayalamScreen extends ConsumerStatefulWidget {
  const ArabiMalayalamScreen({super.key});

  @override
  ConsumerState<ArabiMalayalamScreen> createState() =>
      _ArabiMalayalamScreenState();
}

class _ArabiMalayalamScreenState extends ConsumerState<ArabiMalayalamScreen> {
  final TextEditingController _mlCtrl = TextEditingController();
  final TextEditingController _amCtrl = TextEditingController();
  final FocusNode _amFocus = FocusNode();

  bool _useArabicIndicDigits = false;
  bool _useArabicFa = false;
  bool _isManuallyEdited = false;
  bool _showKeyboard = true;
  bool _isExportingPng = false;
  double _outputFontSize = 26.0;

  static const List<String> _samplePhrases = [
    'മലയാളം',
    'ദുഃഖം',
    'ഭക്തി',
    'ഖാദിം',
    'ബുദ്ധി',
    'എന്റെ കേരളം',
  ];

  @override
  void dispose() {
    _mlCtrl.dispose();
    _amCtrl.dispose();
    _amFocus.dispose();
    super.dispose();
  }

  TextStyle _arabiMalayalamTextStyle(double fontSize, Color color) {
    return GoogleFonts.notoNaskhArabic(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      height: 1.80,
      color: color,
    ).copyWith(
      fontFamilyFallback: const ['Scheherazade New', 'Noto Sans Arabic'],
    );
  }

  TextStyle _malayalamTextStyle(double fontSize, Color color) {
    return GoogleFonts.notoSansMalayalam(
      fontSize: fontSize,
      fontWeight: FontWeight.w500,
      height: 1.55,
      color: color,
    );
  }

  void _retransliterateFromMalayalam() {
    final converted = ArabiMalayalamEngine.transliterate(
      _mlCtrl.text,
      options: ArabiMalayalamOptions(
        useArabicIndicDigits: _useArabicIndicDigits,
        useArabicFa: _useArabicFa,
      ),
    );
    _amCtrl.value = TextEditingValue(
      text: converted,
      selection: TextSelection.collapsed(offset: converted.length),
    );
    setState(() {
      _isManuallyEdited = false;
    });
  }

  int _currentAmCursorOffset() {
    final sel = _amCtrl.selection;
    if (!sel.isValid || sel.baseOffset < 0) {
      return _amCtrl.text.length;
    }
    return sel.extentOffset.clamp(0, _amCtrl.text.length);
  }

  void _applyAmEdit(ArabiMalayalamEditResult res) {
    _amCtrl.value = TextEditingValue(
      text: res.text,
      selection: TextSelection.collapsed(offset: res.cursorOffset),
    );
    setState(() {
      _isManuallyEdited = _mlCtrl.text.trim().isNotEmpty;
    });
  }

  void _onKeyboardDiacritic(String mark) {
    final cursor = _currentAmCursorOffset();
    final res = ArabiMalayalamEngine.insertSmartDiacriticAtCursor(
      _amCtrl.text,
      cursor,
      mark,
    );
    _applyAmEdit(res);
  }

  void _onKeyboardText(String txt) {
    final sel = _amCtrl.selection;
    final text = _amCtrl.text;
    if (sel.isValid && !sel.isCollapsed) {
      final start = sel.start.clamp(0, text.length);
      final end = sel.end.clamp(0, text.length);
      final next = '${text.substring(0, start)}$txt${text.substring(end)}';
      _applyAmEdit(
        ArabiMalayalamEditResult(
          text: next,
          cursorOffset: start + txt.length,
        ),
      );
      return;
    }
    final cursor = _currentAmCursorOffset();
    _applyAmEdit(
      ArabiMalayalamEngine.insertTextAtCursor(text, cursor, txt),
    );
  }

  void _onKeyboardBackspace() {
    final sel = _amCtrl.selection;
    final text = _amCtrl.text;
    if (sel.isValid && !sel.isCollapsed) {
      final start = sel.start.clamp(0, text.length);
      final end = sel.end.clamp(0, text.length);
      final next = '${text.substring(0, start)}${text.substring(end)}';
      _applyAmEdit(
        ArabiMalayalamEditResult(text: next, cursorOffset: start),
      );
      return;
    }
    final cursor = _currentAmCursorOffset();
    _applyAmEdit(ArabiMalayalamEngine.backspaceAtCursor(text, cursor));
  }

  void _clearAll() {
    _mlCtrl.clear();
    _amCtrl.clear();
    setState(() {
      _isManuallyEdited = false;
    });
  }

  Future<void> _copyOutput(AppStrings t) async {
    final txt = _amCtrl.text.trim();
    if (txt.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: txt));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(t.arabiMalayalamCopied),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _shareText(AppStrings t) async {
    final am = _amCtrl.text.trim();
    if (am.isEmpty) return;
    final ml = _mlCtrl.text.trim();
    final combined = ml.isNotEmpty ? '$am\n\n$ml' : am;
    await ExportService.shareText(combined, subject: t.actionArabiMalayalam);
  }

  void _sendToWhiteboard() {
    final am = _amCtrl.text.trim();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WhiteboardScreen(
          initialText: am,
          initialLanguage: WhiteboardLanguage.arabiMalayalam,
        ),
      ),
    );
  }

  Future<Uint8List> _renderCardPngBytes() async {
    const double width = 1080;
    const double padX = 72;
    const double maxW = width - padX * 2;
    final amText = _amCtrl.text.trim();
    final mlText = _mlCtrl.text.trim();

    final amPainter = TextPainter(
      text: TextSpan(
        text: amText,
        style: _arabiMalayalamTextStyle(54, const Color(0xFF064E3B)),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.right,
    )..layout(maxWidth: maxW);

    TextPainter? mlPainter;
    if (mlText.isNotEmpty) {
      mlPainter = TextPainter(
        text: TextSpan(
          text: mlText,
          style: _malayalamTextStyle(30, const Color(0xFF334155)),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.left,
      )..layout(maxWidth: maxW);
    }

    final headerPainter = TextPainter(
      text: TextSpan(
        text: 'Ibadia · Arabi-Malayalam',
        style: GoogleFonts.plusJakartaSans(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF047857),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxW);

    final double contentHeight = 96 +
        headerPainter.height +
        42 +
        amPainter.height +
        (mlPainter != null ? 36 + mlPainter.height : 0) +
        96;
    final double height = contentHeight.clamp(540.0, 2400.0);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));

    // Background & card frame
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, height),
      Paint()..color = const Color(0xFFF4F9F6),
    );
    final cardRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(32, 32, width - 64, height - 64),
      const Radius.circular(28),
    );
    canvas.drawRRect(cardRect, Paint()..color = Colors.white);
    canvas.drawRRect(
      cardRect,
      Paint()
        ..color = const Color(0xFFB7DEC8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );

    double y = 76;
    headerPainter.paint(canvas, Offset(padX, y));
    y += headerPainter.height + 24;

    canvas.drawLine(
      Offset(padX, y),
      Offset(width - padX, y),
      Paint()
        ..color = const Color(0xFFE2EBE6)
        ..strokeWidth = 2,
    );
    y += 28;

    amPainter.paint(canvas, Offset(width - padX - amPainter.width, y));
    y += amPainter.height + 28;

    if (mlPainter != null) {
      canvas.drawLine(
        Offset(padX, y),
        Offset(width - padX, y),
        Paint()
          ..color = const Color(0xFFF1F5F9)
          ..strokeWidth = 2,
      );
      y += 22;
      mlPainter.paint(canvas, Offset(padX, y));
    }

    final picture = recorder.endRecording();
    final img = await picture.toImage(width.toInt(), height.toInt());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  Future<void> _exportPng(AppStrings t, {required bool share}) async {
    if (_amCtrl.text.trim().isEmpty || _isExportingPng) return;
    setState(() => _isExportingPng = true);
    try {
      final bytes = await _renderCardPngBytes();
      if (share) {
        await ExportService.sharePngPages(
          pages: [bytes],
          baseName: 'ibadia_arabi_malayalam',
          title: t.actionArabiMalayalam,
        );
      } else {
        await ExportService.savePngPages(
          pages: [bytes],
          baseName: 'ibadia_arabi_malayalam',
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            kIsWeb || share ? t.arabiMalayalamPngReady : t.arabiMalayalamPngSaved,
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isExportingPng = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final t = ref.watch(stringsProvider);
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSepia = settings.themeMode == 'sepia';
    final Color cardBg = isDark
        ? const Color(0xFF141A17)
        : (isSepia ? const Color(0xFFFFFDF7) : Colors.white);
    final Color cardBorder = isDark
        ? const Color(0xFF23302A)
        : (isSepia ? const Color(0xFFE7DEC9) : const Color(0xFFDDE8E1));

    final hPad = responsivePageHorizontalPadding(
      context,
      tvModeEnabled: settings.tvModeEnabled,
      normalMaxWidth: 1020,
    );

    final hasOutput = _amCtrl.text.trim().isNotEmpty;

    return NoTextScaling(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Compact Top Options Strip
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  selected: _useArabicIndicDigits,
                  label: Text(t.arabiMalayalamDigitsToggle),
                  onSelected: (v) {
                    setState(() => _useArabicIndicDigits = v);
                    if (!_isManuallyEdited && _mlCtrl.text.isNotEmpty) {
                      _retransliterateFromMalayalam();
                    }
                  },
                ),
                FilterChip(
                  selected: _useArabicFa,
                  label: Text(t.arabiMalayalamFaToggle),
                  onSelected: (v) {
                    setState(() => _useArabicFa = v);
                    if (!_isManuallyEdited && _mlCtrl.text.isNotEmpty) {
                      _retransliterateFromMalayalam();
                    }
                  },
                ),
                Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: cardBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Smaller',
                        onPressed: _outputFontSize > 18
                            ? () => setState(() => _outputFontSize -= 2)
                            : null,
                        icon: const Icon(Icons.remove_rounded, size: 17),
                      ),
                      Text(
                        '${_outputFontSize.toInt()}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Larger',
                        onPressed: _outputFontSize < 44
                            ? () => setState(() => _outputFontSize += 2)
                            : null,
                        icon: const Icon(Icons.add_rounded, size: 17),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Split View: Malayalam Input + Arabi-Malayalam Output
            LayoutBuilder(
              builder: (ctx, constraints) {
                final wide = constraints.maxWidth >= 780;
                final mlCard = _buildMalayalamCard(t, cs, cardBg, cardBorder);
                final amCard =
                    _buildArabiMalayalamCard(t, cs, cardBg, cardBorder);

                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: mlCard),
                      const SizedBox(width: 12),
                      Expanded(child: amCard),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    mlCard,
                    const SizedBox(height: 10),
                    amCard,
                  ],
                );
              },
            ),

            const SizedBox(height: 10),

            // Action Toolbar
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: hasOutput ? () => _copyOutput(t) : null,
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: Text(t.arabiMalayalamCopyBtn),
                ),
                OutlinedButton.icon(
                  onPressed: hasOutput || _mlCtrl.text.isNotEmpty
                      ? _clearAll
                      : null,
                  icon: const Icon(Icons.clear_all_rounded, size: 17),
                  label: Text(t.clearLabel),
                ),
                FilledButton.tonalIcon(
                  onPressed: hasOutput ? _sendToWhiteboard : null,
                  icon: const Icon(Icons.draw_rounded, size: 17),
                  label: Text(t.arabiMalayalamSendWhiteboard),
                ),
                OutlinedButton.icon(
                  onPressed: hasOutput && !_isExportingPng
                      ? () => _exportPng(t, share: false)
                      : null,
                  icon: const Icon(Icons.image_rounded, size: 17),
                  label: Text(t.whiteboardSavePng),
                ),
                OutlinedButton.icon(
                  onPressed: hasOutput && !_isExportingPng
                      ? () => _exportPng(t, share: true)
                      : null,
                  icon: const Icon(Icons.share_rounded, size: 17),
                  label: Text(t.whiteboardSharePng),
                ),
                OutlinedButton.icon(
                  onPressed: hasOutput ? () => _shareText(t) : null,
                  icon: const Icon(Icons.ios_share_rounded, size: 17),
                  label: Text(t.share),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // On-Screen Arabi-Malayalam Keyboard Toggle Header
            Row(
              children: [
                Icon(Icons.keyboard_alt_rounded, size: 18, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t.arabiMalayalamKeyboardTitle,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () =>
                      setState(() => _showKeyboard = !_showKeyboard),
                  icon: Icon(
                    _showKeyboard
                        ? Icons.keyboard_hide_rounded
                        : Icons.keyboard_rounded,
                    size: 17,
                  ),
                  label: Text(
                    _showKeyboard
                        ? t.whiteboardCollapsePadLabel
                        : t.arabiMalayalamShowKeyboard,
                  ),
                ),
              ],
            ),

            if (_showKeyboard) ...[
              const SizedBox(height: 6),
              ArabiMalayalamKeyboard(
                isDarkUi: isDark,
                onTapDiacritic: _onKeyboardDiacritic,
                onTapText: _onKeyboardText,
                onBackspace: _onKeyboardBackspace,
                onSpace: () => _onKeyboardText(' '),
                onEnter: () => _onKeyboardText('\n'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMalayalamCard(
    AppStrings t,
    ColorScheme cs,
    Color cardBg,
    Color cardBorder,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.arabiMalayalamInputLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: cs.primary,
                  ),
                ),
              ),
              if (_mlCtrl.text.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: _clearAll,
                  child: Text(t.clearLabel),
                ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _mlCtrl,
            minLines: 3,
            maxLines: 5,
            textDirection: TextDirection.ltr,
            style: _malayalamTextStyle(17, cs.onSurface),
            decoration: InputDecoration(
              hintText: t.arabiMalayalamInputHint,
              hintStyle: _malayalamTextStyle(
                15,
                cs.onSurfaceVariant.withValues(alpha: 0.7),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: cardBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: cardBorder),
              ),
              contentPadding: const EdgeInsets.all(12),
            ),
            onChanged: (_) => _retransliterateFromMalayalam(),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final sample in _samplePhrases)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      label: Text(
                        sample,
                        style: _malayalamTextStyle(12.5, cs.onSurface),
                      ),
                      onPressed: () {
                        _mlCtrl.text = sample;
                        _retransliterateFromMalayalam();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArabiMalayalamCard(
    AppStrings t,
    ColorScheme cs,
    Color cardBg,
    Color cardBorder,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppBranding.primaryEmerald.withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.arabiMalayalamOutputLabel,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: cs.primary,
                  ),
                ),
              ),
              if (_isManuallyEdited && _mlCtrl.text.trim().isNotEmpty)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: _retransliterateFromMalayalam,
                  icon: const Icon(Icons.sync_rounded, size: 15),
                  label: Text(
                    t.arabiMalayalamResync,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Directionality(
            textDirection: TextDirection.rtl,
            child: TextField(
              controller: _amCtrl,
              focusNode: _amFocus,
              minLines: 3,
              maxLines: 6,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              style: _arabiMalayalamTextStyle(_outputFontSize, cs.onSurface),
              decoration: InputDecoration(
                hintText: t.arabiMalayalamOutputHint,
                hintTextDirection: TextDirection.rtl,
                hintStyle: _arabiMalayalamTextStyle(
                  18,
                  cs.onSurfaceVariant.withValues(alpha: 0.55),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: cardBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: cardBorder),
                ),
                contentPadding: const EdgeInsets.all(12),
              ),
              onChanged: (_) {
                setState(() {
                  _isManuallyEdited = _mlCtrl.text.trim().isNotEmpty;
                });
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            t.arabiMalayalamSmartHint,
            style: TextStyle(
              fontSize: 11.5,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
