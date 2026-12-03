import 'dart:io';

import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart'
    as mlkit;

import 'digital_ink_service.dart';

class _NativeDigitalInkBridge implements DigitalInkBridge {
  final mlkit.DigitalInkRecognizerModelManager _modelManager =
      mlkit.DigitalInkRecognizerModelManager();
  final Map<String, mlkit.DigitalInkRecognizer> _recognizers = {};

  bool get _isMobileSupported => Platform.isAndroid || Platform.isIOS;

  @override
  bool get isRecognitionSupported => _isMobileSupported;

  mlkit.DigitalInkRecognizer _recognizerFor(WhiteboardLanguage lang) {
    final tag = lang.bcp47Tag;
    return _recognizers.putIfAbsent(
      tag,
      () => mlkit.DigitalInkRecognizer(languageCode: tag),
    );
  }

  @override
  Future<DigitalInkModelStatus> checkModelStatus(
    WhiteboardLanguage lang,
  ) async {
    if (!_isMobileSupported) {
      return DigitalInkModelStatus.unsupportedOnWeb;
    }
    try {
      final downloaded =
          await _modelManager.isModelDownloaded(lang.bcp47Tag);
      return downloaded
          ? DigitalInkModelStatus.ready
          : DigitalInkModelStatus.notDownloaded;
    } catch (_) {
      return DigitalInkModelStatus.error;
    }
  }

  @override
  Future<DigitalInkModelStatus> downloadModel(WhiteboardLanguage lang) async {
    if (!_isMobileSupported) {
      return DigitalInkModelStatus.unsupportedOnWeb;
    }
    try {
      final already = await _modelManager.isModelDownloaded(lang.bcp47Tag);
      if (already) return DigitalInkModelStatus.ready;
      final ok = await _modelManager.downloadModel(
        lang.bcp47Tag,
        isWifiRequired: false,
      );
      return ok
          ? DigitalInkModelStatus.ready
          : DigitalInkModelStatus.error;
    } catch (_) {
      return DigitalInkModelStatus.error;
    }
  }

  @override
  Future<InkRecognitionOutcome> recognize({
    required WhiteboardLanguage lang,
    required List<InkStrokeData> strokes,
    required double writingWidth,
    required double writingHeight,
  }) async {
    if (!_isMobileSupported) {
      return const InkRecognitionOutcome(candidates: []);
    }
    if (strokes.isEmpty) {
      return const InkRecognitionOutcome(candidates: []);
    }

    try {
      final downloaded =
          await _modelManager.isModelDownloaded(lang.bcp47Tag);
      if (!downloaded) {
        final ok = await _modelManager.downloadModel(
          lang.bcp47Tag,
          isWifiRequired: false,
        );
        if (!ok) {
          return const InkRecognitionOutcome(
            candidates: [],
            errorMessage: 'Model download failed',
          );
        }
      }

      final ink = mlkit.Ink();
      for (final s in strokes) {
        if (s.points.isEmpty) continue;
        final stroke = mlkit.Stroke();
        for (final p in s.points) {
          stroke.points.add(mlkit.StrokePoint(x: p.x, y: p.y, t: p.t));
        }
        ink.strokes.add(stroke);
      }

      if (ink.strokes.isEmpty) {
        return const InkRecognitionOutcome(candidates: []);
      }

      final recognizer = _recognizerFor(lang);
      final context = mlkit.DigitalInkRecognitionContext(
        writingArea: mlkit.WritingArea(
          width: writingWidth > 10 ? writingWidth : 800.0,
          height: writingHeight > 10 ? writingHeight : 600.0,
        ),
      );

      final rawCandidates = await recognizer.recognize(ink, context: context);
      final unique = <String>[];
      final seen = <String>{};
      for (final candidate in rawCandidates) {
        final trimmed = candidate.text.trim();
        if (trimmed.isEmpty) continue;
        if (seen.add(trimmed)) {
          unique.add(trimmed);
          if (unique.length >= 5) break;
        }
      }
      return InkRecognitionOutcome(candidates: unique);
    } catch (e) {
      return InkRecognitionOutcome(
        candidates: const [],
        errorMessage: e.toString(),
      );
    }
  }

  @override
  Future<void> dispose() async {
    final items = _recognizers.values.toList();
    _recognizers.clear();
    for (final r in items) {
      try {
        await r.close();
      } catch (_) {}
    }
  }
}

DigitalInkBridge createPlatformDigitalInkBridge() => _NativeDigitalInkBridge();
