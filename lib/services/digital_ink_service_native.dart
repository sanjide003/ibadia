import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart'
    as mlkit;

import 'digital_ink_service.dart';

class _NativeDigitalInkBridge implements DigitalInkBridge {
  static const String _handwritingApiUrl =
      'https://inputtools.google.com/request?ime=handwriting&app=translate';

  final mlkit.DigitalInkRecognizerModelManager _modelManager =
      mlkit.DigitalInkRecognizerModelManager();
  final Map<String, mlkit.DigitalInkRecognizer> _recognizers = {};
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 7),
      receiveTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 7),
      headers: const {'Content-Type': 'application/json'},
    ),
  );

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
  Future<DigitalInkDownloadOutcome> downloadModel(
    WhiteboardLanguage lang,
  ) async {
    if (!_isMobileSupported) {
      return const DigitalInkDownloadOutcome(
        status: DigitalInkModelStatus.unsupportedOnWeb,
      );
    }
    try {
      final already = await _modelManager.isModelDownloaded(lang.bcp47Tag);
      if (already) {
        return const DigitalInkDownloadOutcome(
          status: DigitalInkModelStatus.ready,
        );
      }

      final ok = await _modelManager
          .downloadModel(
            lang.bcp47Tag,
            isWifiRequired: false,
          )
          .timeout(const Duration(seconds: 45));

      if (ok) {
        final verified =
            await _modelManager.isModelDownloaded(lang.bcp47Tag);
        if (verified) {
          return const DigitalInkDownloadOutcome(
            status: DigitalInkModelStatus.ready,
          );
        }
      }
      return const DigitalInkDownloadOutcome(
        status: DigitalInkModelStatus.error,
        errorMessage: 'Offline pack download did not complete',
      );
    } on PlatformException catch (e) {
      return DigitalInkDownloadOutcome(
        status: DigitalInkModelStatus.error,
        errorMessage: e.message ?? e.code,
      );
    } catch (e) {
      return DigitalInkDownloadOutcome(
        status: DigitalInkModelStatus.error,
        errorMessage: e.toString(),
      );
    }
  }

  @override
  Future<InkRecognitionOutcome> recognize({
    required WhiteboardLanguage lang,
    required List<InkStrokeData> strokes,
    required double writingWidth,
    required double writingHeight,
  }) async {
    if (!_isMobileSupported || strokes.isEmpty) {
      return const InkRecognitionOutcome(candidates: []);
    }

    String? mlKitError;
    try {
      final downloaded =
          await _modelManager.isModelDownloaded(lang.bcp47Tag);
      if (downloaded) {
        final offlineCandidates = await _recognizeViaMlKit(
          lang: lang,
          strokes: strokes,
          writingWidth: writingWidth,
          writingHeight: writingHeight,
        );
        if (offlineCandidates.isNotEmpty) {
          return InkRecognitionOutcome(
            candidates: offlineCandidates,
            source: InkRecognitionSource.mlKitOffline,
          );
        }
      } else if (lang == WhiteboardLanguage.arabiMalayalam) {
        final arDownloaded = await _modelManager.isModelDownloaded('ar');
        if (arDownloaded) {
          final arCandidates = await _recognizeViaMlKit(
            lang: WhiteboardLanguage.arabic,
            strokes: strokes,
            writingWidth: writingWidth,
            writingHeight: writingHeight,
          );
          if (arCandidates.isNotEmpty) {
            return InkRecognitionOutcome(
              candidates: arCandidates,
              source: InkRecognitionSource.mlKitOffline,
            );
          }
        }
      }
    } catch (e) {
      mlKitError = e.toString();
    }

    // Automatic free Handwriting Recognition API fallback when offline model
    // is not yet cached or Play Services ML Kit is unavailable.
    final apiOutcome = await _recognizeViaFreeApi(
      lang: lang,
      strokes: strokes,
      writingWidth: writingWidth,
      writingHeight: writingHeight,
    );
    if (apiOutcome.candidates.isNotEmpty) {
      return apiOutcome;
    }

    return InkRecognitionOutcome(
      candidates: const [],
      errorMessage: apiOutcome.errorMessage ?? mlKitError,
    );
  }

  Future<List<String>> _recognizeViaMlKit({
    required WhiteboardLanguage lang,
    required List<InkStrokeData> strokes,
    required double writingWidth,
    required double writingHeight,
  }) async {
    final ink = mlkit.Ink();
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      final stroke = mlkit.Stroke();
      for (final p in s.points) {
        stroke.points.add(mlkit.StrokePoint(x: p.x, y: p.y, t: p.t));
      }
      ink.strokes.add(stroke);
    }
    if (ink.strokes.isEmpty) return const [];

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
    return unique;
  }

  Future<InkRecognitionOutcome> _recognizeViaFreeApi({
    required WhiteboardLanguage lang,
    required List<InkStrokeData> strokes,
    required double writingWidth,
    required double writingHeight,
  }) async {
    int? baseTime;
    final inkPayload = <List<List<int>>>[];
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      baseTime ??= s.points.first.t;
      final xs = <int>[];
      final ys = <int>[];
      final ts = <int>[];
      for (final p in s.points) {
        xs.add(p.x.round());
        ys.add(p.y.round());
        ts.add(math.max(0, p.t - baseTime));
      }
      inkPayload.add([xs, ys, ts]);
    }

    if (inkPayload.isEmpty) {
      return const InkRecognitionOutcome(candidates: []);
    }

    try {
      final response = await _dio.post<dynamic>(
        _handwritingApiUrl,
        data: <String, dynamic>{
          'options': 'enable_pre_space',
          'requests': [
            <String, dynamic>{
              'writing_guide': <String, int>{
                'writing_area_width':
                    (writingWidth > 10 ? writingWidth : 800.0).round(),
                'writing_area_height':
                    (writingHeight > 10 ? writingHeight : 600.0).round(),
              },
              'ink': inkPayload,
              'language': lang.bcp47Tag,
            },
          ],
        },
      );

      final candidates = _parseInputToolsResponse(response.data);
      return InkRecognitionOutcome(
        candidates: candidates,
        source: candidates.isNotEmpty
            ? InkRecognitionSource.cloudHandwritingApi
            : InkRecognitionSource.none,
      );
    } on DioException catch (e) {
      return InkRecognitionOutcome(
        candidates: const [],
        errorMessage: e.message ?? 'Network error during recognition',
      );
    } catch (e) {
      return InkRecognitionOutcome(
        candidates: const [],
        errorMessage: e.toString(),
      );
    }
  }

  List<String> _parseInputToolsResponse(dynamic data) {
    if (data is! List || data.length < 2) return const [];
    if (data[0]?.toString() != 'SUCCESS') return const [];
    final entries = data[1];
    if (entries is! List || entries.isEmpty) return const [];

    final unique = <String>[];
    final seen = <String>{};

    void addCandidate(dynamic value) {
      if (value == null) return;
      final trimmed = value.toString().trim();
      if (trimmed.isEmpty) return;
      if (seen.add(trimmed) && unique.length < 5) {
        unique.add(trimmed);
      }
    }

    final first = entries.first;
    if (first is List && first.length >= 2 && first[1] is List) {
      for (final item in first[1] as List) {
        addCandidate(item);
      }
    } else if (first is Map && first['result'] is List) {
      for (final group in first['result'] as List) {
        if (group is List) {
          for (final item in group) {
            addCandidate(item);
          }
        } else {
          addCandidate(group);
        }
      }
    }
    return unique;
  }

  @override
  Future<void> dispose() async {
    _dio.close(force: false);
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
