import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/digital_ink_types.dart';
import '../services/export_service.dart';
import '../widgets/arabi_malayalam_studio_tab.dart';
import '../widgets/tv_mode_widgets.dart';
import 'whiteboard_screen.dart';

class ArabiMalayalamScreen extends ConsumerStatefulWidget {
  const ArabiMalayalamScreen({super.key});

  @override
  ConsumerState<ArabiMalayalamScreen> createState() =>
      _ArabiMalayalamScreenState();
}

class _ArabiMalayalamScreenState extends ConsumerState<ArabiMalayalamScreen> {
  final TextEditingController _studioCtrl = TextEditingController();

  bool _useArabicIndicDigits = true;
  bool _useArabicFa = false;
  bool _isExportingPng = false;
  double _outputFontSize = 24.0;
  String _currentOutput = '';

  @override
  void dispose() {
    _studioCtrl.dispose();
    super.dispose();
  }

  TextStyle _arabiMalayalamPngStyle(double fontSize, Color color) {
    return GoogleFonts.amiri(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      height: 1.65,
      color: color,
    ).copyWith(
      fontFamilyFallback: const [
        'Noto Naskh Arabic',
        'Scheherazade New',
        'Noto Sans Arabic',
      ],
    );
  }

  Future<void> _shareText(AppStrings t) async {
    final am = _studioCtrl.text.trim();
    if (am.isEmpty) return;
    await ExportService.shareText(am, subject: t.actionArabiMalayalam);
  }

  void _sendToWhiteboard() {
    final am = _studioCtrl.text.trim();
    if (am.isEmpty) return;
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
    final amText = _studioCtrl.text.trim();

    final amPainter = TextPainter(
      text: TextSpan(
        text: amText,
        style: _arabiMalayalamPngStyle(54, const Color(0xFF064E3B)),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.right,
    )..layout(maxWidth: maxW);

    final headerPainter = TextPainter(
      text: TextSpan(
        text: 'Ibadia · Arabi-Malayalam Studio',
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
        96;
    final double height = contentHeight.clamp(520.0, 2400.0);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width, height));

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

    final picture = recorder.endRecording();
    final img = await picture.toImage(width.toInt(), height.toInt());
    final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  Future<void> _exportPng(AppStrings t, {required bool share}) async {
    if (_studioCtrl.text.trim().isEmpty || _isExportingPng) return;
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
      normalMaxWidth: 1120,
    );

    final bool hasOutput = _currentOutput.trim().isNotEmpty;

    return NoTextScaling(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 2),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilterChip(
                    selected: _useArabicIndicDigits,
                    label: Text(t.arabiMalayalamDigitsToggle),
                    onSelected: (v) =>
                        setState(() => _useArabicIndicDigits = v),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    selected: _useArabicFa,
                    label: Text(t.arabiMalayalamFaToggle),
                    onSelected: (v) => setState(() => _useArabicFa = v),
                  ),
                  const SizedBox(width: 8),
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
            ),
          ),

          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: (hPad - 12).clamp(0.0, 24.0),
              ),
              child: ArabiMalayalamStudioTab(
                externalController: _studioCtrl,
                useFa: _useArabicFa,
                arabicDigits: _useArabicIndicDigits,
                outputFontSize: _outputFontSize,
                onTextChanged: (value) {
                  if (_currentOutput.isEmpty != value.isEmpty ||
                      _currentOutput != value) {
                    setState(() => _currentOutput = value);
                  }
                },
              ),
            ),
          ),

          Container(
            padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 10),
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(top: BorderSide(color: cardBorder)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: hasOutput ? _sendToWhiteboard : null,
                    icon: const Icon(Icons.draw_rounded, size: 17),
                    label: Text(t.arabiMalayalamSendWhiteboard),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: hasOutput && !_isExportingPng
                        ? () => _exportPng(t, share: false)
                        : null,
                    icon: const Icon(Icons.image_rounded, size: 17),
                    label: Text(t.whiteboardSavePng),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: hasOutput && !_isExportingPng
                        ? () => _exportPng(t, share: true)
                        : null,
                    icon: const Icon(Icons.share_rounded, size: 17),
                    label: Text(t.whiteboardSharePng),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: hasOutput ? () => _shareText(t) : null,
                    icon: const Icon(Icons.ios_share_rounded, size: 17),
                    label: Text(t.share),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
