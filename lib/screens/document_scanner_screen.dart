import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:file_saver/file_saver.dart';
import '../core/config/ibadia_folders.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/document_scanner_bridge.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../widgets/web_pwa_widgets.dart';

enum ScannerEntryMode { camera, gallery }

enum _ScannerStage { camera, cropEdit, review }

class _ScanPageData {
  final String id;
  final String sourcePath;
  final Uint8List sourceBytes;
  final int sourceWidth;
  final int sourceHeight;
  String processedPath;
  Uint8List processedBytes;
  int processedWidth;
  int processedHeight;
  List<Offset> corners;
  List<Offset> autoDetectedCorners;
  ScanFilterMode filter;
  int quarterTurns;
  final bool fromCamera;

  _ScanPageData({
    required this.id,
    required this.sourcePath,
    required this.sourceBytes,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.processedPath,
    required this.processedBytes,
    required this.processedWidth,
    required this.processedHeight,
    required this.corners,
    required this.autoDetectedCorners,
    required this.filter,
    required this.quarterTurns,
    required this.fromCamera,
  });
}

/// Custom built-in offline Document Scanner & Multi-Page PDF Studio.
/// Uses Flutter `camera` + bundled native OpenCV (`org.opencv:opencv:4.14.0`)
/// through `com.ibadia/scanner` with zero Play Services, cloud APIs, or downloads.
class DocumentScannerScreen extends ConsumerStatefulWidget {
  final ScannerEntryMode initialMode;

  const DocumentScannerScreen({
    super.key,
    required this.initialMode,
  });

  @override
  ConsumerState<DocumentScannerScreen> createState() =>
      _DocumentScannerScreenState();
}

class _DocumentScannerScreenState extends ConsumerState<DocumentScannerScreen>
    with WidgetsBindingObserver {
  static const Color _emerald = Color(0xFF047857);
  static const Color _mint = Color(0xFF6EE7B7);
  static const Color _darkBg = Color(0xFF0B120F);
  static const Color _cardBg = Color(0xFF13201A);

  final ImagePicker _imagePicker = ImagePicker();
  final List<_ScanPageData> _pages = [];

  _ScannerStage _stage = _ScannerStage.camera;
  ScanPageSizePreset _pageSizePreset = ScanPageSizePreset.a4;

  // Camera state
  CameraController? _camCtrl;
  List<CameraDescription> _cameras = const [];
  bool _camInitializing = false;
  bool _camReady = false;
  bool _camStreaming = false;
  bool _camError = false;
  bool _scannerInitOk = false;
  FlashMode _flashMode = FlashMode.off;
  bool _autoCapture = true;
  bool _capturing = false;
  bool _captureFlash = false;

  // Real-time edge detection state
  bool _detectBusy = false;
  DateTime _lastDetectMs = DateTime.fromMillisecondsSinceEpoch(0);
  List<Offset>? _liveQuad;
  List<Offset>? _prevStableQuad;
  int _stableFrames = 0;
  static const int _stableFramesNeeded = 5;

  // Crop & Filter editor state
  int _editingIndex = -1;
  int? _retakeTargetIndex;
  bool _editPreviewProcessed = false;
  bool _editBusy = false;
  List<Offset> _draftCorners = List<Offset>.from(ScanQuadResult.fullQuad);
  ScanFilterMode _draftFilter = ScanFilterMode.magicColor;
  int _draftQuarterTurns = 0;
  Uint8List? _draftPreviewBytes;
  int _activeCornerDrag = -1;
  Rect _lastImageRect = Rect.zero;

  // Global busy / export state
  bool _processingImport = false;
  bool _exportingPdf = false;
  String _busyLabel = '';
  int _pageSeq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialMode == ScannerEntryMode.gallery ||
        !DocumentScannerBridge.instance.isNativeOpenCvSupported) {
      _stage = _ScannerStage.review;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_pickGalleryImages(closeIfEmpty: true));
        }
      });
    } else {
      _stage = _ScannerStage.camera;
      unawaited(_initCameraAndScanner());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ctrl = _camCtrl;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_stage == _ScannerStage.camera) {
        unawaited(_disposeCamera());
      }
    } else if (state == AppLifecycleState.resumed &&
        _stage == _ScannerStage.camera &&
        !_camReady &&
        !_camInitializing) {
      unawaited(_initCameraAndScanner());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_disposeCamera());
    unawaited(DocumentScannerBridge.instance.cleanupTempFiles());
    super.dispose();
  }

  String _nextId() {
    _pageSeq += 1;
    return '${DateTime.now().microsecondsSinceEpoch}_$_pageSeq';
  }

  Future<void> _initCameraAndScanner() async {
    if (_camInitializing || !mounted) return;
    setState(() {
      _camInitializing = true;
      _camError = false;
    });

    try {
      final ok = await DocumentScannerBridge.instance.initScanner();
      _scannerInitOk = ok;

      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _camInitializing = false;
            _camError = true;
          });
        }
        return;
      }

      CameraDescription chosen = _cameras[0];
      for (final c in _cameras) {
        if (c.lensDirection == CameraLensDirection.back) {
          chosen = c;
          break;
        }
      }

      final ctrl = CameraController(
        chosen,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await ctrl.initialize();
      try {
        await ctrl.setFlashMode(_flashMode);
      } catch (_) {}

      if (!mounted) {
        await ctrl.dispose();
        return;
      }

      _camCtrl = ctrl;
      setState(() {
        _camInitializing = false;
        _camReady = true;
        _camError = false;
      });
      if (_stage == _ScannerStage.camera) {
        await _startImageStream();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _camInitializing = false;
          _camReady = false;
          _camError = true;
        });
      }
    }
  }

  Future<void> _disposeCamera() async {
    final ctrl = _camCtrl;
    _camCtrl = null;
    _camReady = false;
    _camStreaming = false;
    if (ctrl != null) {
      try {
        if (ctrl.value.isStreamingImages) {
          await ctrl.stopImageStream();
        }
      } catch (_) {}
      try {
        await ctrl.dispose();
      } catch (_) {}
    }
  }

  Future<void> _startImageStream() async {
    final ctrl = _camCtrl;
    if (ctrl == null ||
        !ctrl.value.isInitialized ||
        _camStreaming ||
        !_scannerInitOk) {
      return;
    }
    try {
      _camStreaming = true;
      await ctrl.startImageStream(_onCameraFrame);
    } catch (_) {
      _camStreaming = false;
    }
  }

  Future<void> _stopImageStream() async {
    final ctrl = _camCtrl;
    if (ctrl == null || !_camStreaming) return;
    _camStreaming = false;
    try {
      if (ctrl.value.isStreamingImages) {
        await ctrl.stopImageStream();
      }
    } catch (_) {}
  }

  void _onCameraFrame(CameraImage image) {
    if (!mounted ||
        _stage != _ScannerStage.camera ||
        _capturing ||
        _detectBusy ||
        !_scannerInitOk ||
        image.planes.isEmpty) {
      return;
    }
    final now = DateTime.now();
    if (now.difference(_lastDetectMs).inMilliseconds < 180) return;
    _lastDetectMs = now;
    _detectBusy = true;

    final plane = image.planes[0];
    final yBytes = Uint8List.fromList(plane.bytes);
    final width = image.width;
    final height = image.height;
    final rowStride = plane.bytesPerRow;
    final sensorOrientation = _camCtrl?.description.sensorOrientation ?? 90;

    unawaited(() async {
      try {
        final quad = await DocumentScannerBridge.instance.detectQuadFromYPlane(
          yBytes: yBytes,
          width: width,
          height: height,
          rowStride: rowStride,
          sensorOrientation: sensorOrientation,
        );
        if (!mounted || _stage != _ScannerStage.camera || _capturing) return;
        if (quad.busy) return;

        if (!quad.found || quad.corners.length != 4 || quad.areaRatio < 0.10) {
          _prevStableQuad = null;
          _stableFrames = 0;
          if (_liveQuad != null) {
            setState(() => _liveQuad = null);
          }
          return;
        }

        // Smooth quad jitter slightly for a crisp live overlay
        final smoothed = _smoothQuad(_liveQuad, quad.corners);
        final prev = _prevStableQuad;
        if (quad.areaRatio > 0.16 && prev != null && prev.length == 4) {
          double maxDelta = 0.0;
          for (int i = 0; i < 4; i++) {
            final d = (quad.corners[i] - prev[i]).distance;
            if (d > maxDelta) maxDelta = d;
          }
          if (maxDelta < 0.045) {
            _stableFrames += 1;
          } else {
            _stableFrames = 0;
          }
        } else {
          _stableFrames = 0;
        }
        _prevStableQuad = quad.corners;

        setState(() => _liveQuad = smoothed);

        if (_autoCapture &&
            !_capturing &&
            _stableFrames >= _stableFramesNeeded) {
          _stableFrames = 0;
          _prevStableQuad = null;
          unawaited(HapticFeedback.mediumImpact());
          unawaited(_capturePhoto(replaceIndex: _retakeTargetIndex));
        }
      } finally {
        _detectBusy = false;
      }
    }());
  }

  List<Offset> _smoothQuad(List<Offset>? prev, List<Offset> next) {
    if (prev == null || prev.length != 4) return next;
    const double alpha = 0.52;
    return [
      Offset.lerp(prev[0], next[0], alpha)!,
      Offset.lerp(prev[1], next[1], alpha)!,
      Offset.lerp(prev[2], next[2], alpha)!,
      Offset.lerp(prev[3], next[3], alpha)!,
    ];
  }

  Future<void> _cycleFlash() async {
    final ctrl = _camCtrl;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final next = _flashMode == FlashMode.off
        ? FlashMode.auto
        : _flashMode == FlashMode.auto
            ? FlashMode.torch
            : FlashMode.off;
    try {
      await ctrl.setFlashMode(next);
      if (mounted) setState(() => _flashMode = next);
    } catch (_) {}
  }

  Future<void> _capturePhoto({int? replaceIndex}) async {
    final ctrl = _camCtrl;
    if (ctrl == null || !ctrl.value.isInitialized || _capturing) return;

    final t = ref.read(stringsProvider);
    setState(() {
      _capturing = true;
      _captureFlash = true;
      _stableFrames = 0;
      _busyLabel = t.scannerProcessing;
    });
    Future<void>.delayed(const Duration(milliseconds: 140), () {
      if (mounted && _captureFlash) setState(() => _captureFlash = false);
    });

    try {
      await _stopImageStream();
      final xfile = await ctrl.takePicture();
      final rawBytes = await xfile.readAsBytes();
      final id = _nextId();
      final savedSrc = await DocumentScannerBridge.instance
          .writeTempSourceBytes(rawBytes, 'src_$id.jpg');
      final effectiveSrcPath = savedSrc ?? xfile.path;

      final page = await _processSourceIntoPage(
        id: id,
        sourcePath: effectiveSrcPath,
        sourceBytes: rawBytes,
        fromCamera: true,
        filter: ScanFilterMode.magicColor,
      );
      if (!mounted) return;
      if (page != null) {
        setState(() {
          if (replaceIndex != null &&
              replaceIndex >= 0 &&
              replaceIndex < _pages.length) {
            _pages[replaceIndex] = page;
            _retakeTargetIndex = null;
            _stage = _ScannerStage.review;
          } else {
            _pages.add(page);
          }
          _liveQuad = null;
          _prevStableQuad = null;
        });
      }
    } catch (_) {
      if (mounted) {
        showTopForegroundNotice(
          context,
          message: t.scannerExportFailed,
          textDirection: t.textDirection,
          icon: Icons.error_outline_rounded,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _capturing = false;
          _captureFlash = false;
          _busyLabel = '';
        });
        if (_stage == _ScannerStage.camera) {
          await _startImageStream();
        }
      }
    }
  }

  Future<ui.Size> _decodeImageSize(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final sz = ui.Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      frame.image.dispose();
      codec.dispose();
      return sz;
    } catch (_) {
      return const ui.Size(1240, 1754);
    }
  }

  Future<_ScanPageData?> _processSourceIntoPage({
    required String id,
    required String sourcePath,
    required Uint8List sourceBytes,
    required bool fromCamera,
    ScanFilterMode filter = ScanFilterMode.magicColor,
  }) async {
    final bridge = DocumentScannerBridge.instance;
    if (bridge.isNativeOpenCvSupported && sourcePath.isNotEmpty) {
      final quad = await bridge.detectQuadFromFile(sourcePath);
      final initialCorners =
          quad.found && quad.corners.length == 4 && quad.areaRatio > 0.08
              ? List<Offset>.from(quad.corners)
              : List<Offset>.from(ScanQuadResult.fullQuad);

      final processed = await bridge.processDocumentPage(
        sourcePath: sourcePath,
        sourceBytes: sourceBytes,
        corners: initialCorners,
        filter: filter,
        quarterTurns: 0,
        outputFileName: 'proc_$id.jpg',
        maxDim: 2200,
      );

      final srcSz = (quad.width > 0 && quad.height > 0)
          ? ui.Size(quad.width.toDouble(), quad.height.toDouble())
          : await _decodeImageSize(sourceBytes);

      final outBytes = processed.ok && processed.bytes != null
          ? processed.bytes!
          : sourceBytes;
      final outSz = processed.ok && processed.width > 0 && processed.height > 0
          ? ui.Size(processed.width.toDouble(), processed.height.toDouble())
          : srcSz;

      return _ScanPageData(
        id: id,
        sourcePath: sourcePath,
        sourceBytes: sourceBytes,
        sourceWidth: srcSz.width.round(),
        sourceHeight: srcSz.height.round(),
        processedPath: processed.ok ? processed.path : sourcePath,
        processedBytes: outBytes,
        processedWidth: outSz.width.round(),
        processedHeight: outSz.height.round(),
        corners: initialCorners,
        autoDetectedCorners: List<Offset>.from(initialCorners),
        filter: filter,
        quarterTurns: 0,
        fromCamera: fromCamera,
      );
    }

    // Web graceful fallback (in-memory image -> PDF)
    final sz = await _decodeImageSize(sourceBytes);
    return _ScanPageData(
      id: id,
      sourcePath: '',
      sourceBytes: sourceBytes,
      sourceWidth: sz.width.round(),
      sourceHeight: sz.height.round(),
      processedPath: '',
      processedBytes: sourceBytes,
      processedWidth: sz.width.round(),
      processedHeight: sz.height.round(),
      corners: List<Offset>.from(ScanQuadResult.fullQuad),
      autoDetectedCorners: List<Offset>.from(ScanQuadResult.fullQuad),
      filter: ScanFilterMode.original,
      quarterTurns: 0,
      fromCamera: fromCamera,
    );
  }

  Future<void> _pickGalleryImages({bool closeIfEmpty = false}) async {
    final t = ref.read(stringsProvider);
    try {
      final picked = await _imagePicker.pickMultiImage(imageQuality: 95);
      if (!mounted) return;
      if (picked.isEmpty) {
        if (closeIfEmpty && _pages.isEmpty) {
          Navigator.of(context).pop();
        }
        return;
      }

      if (_stage == _ScannerStage.camera) {
        await _stopImageStream();
      }
      setState(() {
        _processingImport = true;
        _busyLabel = t.scannerProcessing;
      });

      final bridge = DocumentScannerBridge.instance;
      if (bridge.isNativeOpenCvSupported && !_scannerInitOk) {
        _scannerInitOk = await bridge.initScanner();
      }

      final added = <_ScanPageData>[];
      for (final xfile in picked) {
        final rawBytes = await xfile.readAsBytes();
        final id = _nextId();
        String srcPath = '';
        if (bridge.isNativeOpenCvSupported) {
          final saved = await bridge.writeTempSourceBytes(
            rawBytes,
            'src_$id.jpg',
          );
          srcPath = saved ?? xfile.path;
        }
        final page = await _processSourceIntoPage(
          id: id,
          sourcePath: srcPath,
          sourceBytes: rawBytes,
          fromCamera: false,
          filter: bridge.isNativeOpenCvSupported
              ? ScanFilterMode.magicColor
              : ScanFilterMode.original,
        );
        if (page != null) added.add(page);
      }

      if (!mounted) return;
      if (added.isNotEmpty) {
        setState(() {
          _pages.addAll(added);
          _stage = _ScannerStage.review;
        });
        await _disposeCamera();
      } else if (closeIfEmpty && _pages.isEmpty) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        showTopForegroundNotice(
          context,
          message: t.scannerExportFailed,
          textDirection: t.textDirection,
          icon: Icons.error_outline_rounded,
        );
        if (closeIfEmpty && _pages.isEmpty) {
          Navigator.of(context).pop();
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _processingImport = false;
          _busyLabel = '';
        });
      }
    }
  }

  Future<void> _openCameraStage() async {
    if (!DocumentScannerBridge.instance.isNativeOpenCvSupported) {
      await _pickGalleryImages();
      return;
    }
    setState(() {
      _stage = _ScannerStage.camera;
      _liveQuad = null;
      _prevStableQuad = null;
      _stableFrames = 0;
    });
    if (!_camReady) {
      await _initCameraAndScanner();
    } else {
      await _startImageStream();
    }
  }

  Future<void> _openReviewStage() async {
    await _stopImageStream();
    await _disposeCamera();
    if (mounted) {
      setState(() => _stage = _ScannerStage.review);
    }
  }

  void _openCropEditor(int index) {
    if (index < 0 || index >= _pages.length) return;
    final p = _pages[index];
    setState(() {
      _editingIndex = index;
      _draftCorners = List<Offset>.from(p.corners);
      _draftFilter = p.filter;
      _draftQuarterTurns = p.quarterTurns;
      _draftPreviewBytes = p.processedBytes;
      _editPreviewProcessed = false;
      _activeCornerDrag = -1;
      _stage = _ScannerStage.cropEdit;
    });
  }

  Future<void> _refreshEditPreview({bool showAfter = true}) async {
    if (_editingIndex < 0 || _editingIndex >= _pages.length) return;
    final p = _pages[_editingIndex];
    if (!DocumentScannerBridge.instance.isNativeOpenCvSupported) {
      setState(() {
        _editPreviewProcessed = showAfter;
        _draftPreviewBytes = p.sourceBytes;
      });
      return;
    }
    setState(() => _editBusy = true);
    try {
      final res = await DocumentScannerBridge.instance.processDocumentPage(
        sourcePath: p.sourcePath,
        sourceBytes: p.sourceBytes,
        corners: _draftCorners,
        filter: _draftFilter,
        quarterTurns: _draftQuarterTurns,
        outputFileName: 'prev_${p.id}.jpg',
        maxDim: 1600,
      );
      if (!mounted) return;
      if (res.ok && res.bytes != null) {
        setState(() {
          _draftPreviewBytes = res.bytes!;
          if (showAfter) _editPreviewProcessed = true;
        });
      }
    } finally {
      if (mounted) setState(() => _editBusy = false);
    }
  }

  Future<void> _applyCropEdit() async {
    if (_editingIndex < 0 || _editingIndex >= _pages.length) return;
    final p = _pages[_editingIndex];
    final t = ref.read(stringsProvider);

    setState(() {
      _editBusy = true;
      _busyLabel = t.scannerProcessing;
    });
    try {
      if (DocumentScannerBridge.instance.isNativeOpenCvSupported) {
        final res = await DocumentScannerBridge.instance.processDocumentPage(
          sourcePath: p.sourcePath,
          sourceBytes: p.sourceBytes,
          corners: _draftCorners,
          filter: _draftFilter,
          quarterTurns: _draftQuarterTurns,
          outputFileName: 'proc_${p.id}_${DateTime.now().millisecondsSinceEpoch}.jpg',
          maxDim: 2200,
        );
        if (res.ok && res.bytes != null) {
          p.processedPath = res.path;
          p.processedBytes = res.bytes!;
          if (res.width > 0) p.processedWidth = res.width;
          if (res.height > 0) p.processedHeight = res.height;
        }
      }
      p.corners = List<Offset>.from(_draftCorners);
      p.filter = _draftFilter;
      p.quarterTurns = _draftQuarterTurns;
      if (mounted) {
        setState(() {
          _editingIndex = -1;
          _stage = _ScannerStage.review;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _editBusy = false;
          _busyLabel = '';
        });
      }
    }
  }

  Future<void> _applyFilterToAll(ScanFilterMode filter) async {
    final t = ref.read(stringsProvider);
    if (!DocumentScannerBridge.instance.isNativeOpenCvSupported) return;
    setState(() {
      _editBusy = true;
      _busyLabel = t.scannerProcessing;
    });
    try {
      for (final p in _pages) {
        final res = await DocumentScannerBridge.instance.processDocumentPage(
          sourcePath: p.sourcePath,
          sourceBytes: p.sourceBytes,
          corners: p.id == (_editingIndex >= 0 ? _pages[_editingIndex].id : '')
              ? _draftCorners
              : p.corners,
          filter: filter,
          quarterTurns:
              p.id == (_editingIndex >= 0 ? _pages[_editingIndex].id : '')
                  ? _draftQuarterTurns
                  : p.quarterTurns,
          outputFileName:
              'proc_${p.id}_${DateTime.now().millisecondsSinceEpoch}.jpg',
          maxDim: 2200,
        );
        if (res.ok && res.bytes != null) {
          p.processedPath = res.path;
          p.processedBytes = res.bytes!;
          if (res.width > 0) p.processedWidth = res.width;
          if (res.height > 0) p.processedHeight = res.height;
        }
        p.filter = filter;
      }
      if (_editingIndex >= 0 && _editingIndex < _pages.length) {
        _draftFilter = filter;
        _draftPreviewBytes = _pages[_editingIndex].processedBytes;
      }
      if (mounted) {
        showTopForegroundNotice(
          context,
          message: t.scannerAppliedAllNotice,
          textDirection: t.textDirection,
          icon: Icons.auto_fix_high_rounded,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _editBusy = false;
          _busyLabel = '';
        });
      }
    }
  }

  String _defaultPdfFileName() {
    final now = DateTime.now();
    String p2(int v) => v.toString().padLeft(2, '0');
    return 'Scan_${now.year}${p2(now.month)}${p2(now.day)}_${p2(now.hour)}${p2(now.minute)}${p2(now.second)}';
  }

  Future<String?> _promptPdfFileName(AppStrings t) async {
    final ctrl = TextEditingController(text: _defaultPdfFileName());
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.scannerSaveNameTitle),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: t.scannerSaveNameHint,
              suffixText: '.pdf',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onSubmitted: (val) => Navigator.pop(ctx, val),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t.anyFileCancel),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
              label: Text(t.scannerCreatePdfBtn),
              onPressed: () => Navigator.pop(ctx, ctrl.text),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (res == null) return null;
    final sanitized = res
        .trim()
        .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return sanitized.isEmpty ? _defaultPdfFileName() : sanitized;
  }

  Future<void> _exportPdf() async {
    if (_pages.isEmpty || _exportingPdf) return;
    final t = ref.read(stringsProvider);
    final stem = await _promptPdfFileName(t);
    if (stem == null || !mounted) return;
    final fullFileName = '$stem.pdf';

    setState(() {
      _exportingPdf = true;
      _busyLabel = t.scannerExportingPdf;
    });

    try {
      final doc = pw.Document(title: stem, author: 'Ibadia');
      for (final p in _pages) {
        final bytes = p.processedBytes;
        final img = pw.MemoryImage(bytes);
        final w = p.processedWidth > 0 ? p.processedWidth.toDouble() : 1240.0;
        final h = p.processedHeight > 0 ? p.processedHeight.toDouble() : 1754.0;
        final isLandscape = w > h;

        final PdfPageFormat format;
        final double pad;
        switch (_pageSizePreset) {
          case ScanPageSizePreset.a4:
            format = isLandscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
            pad = 12;
            break;
          case ScanPageSizePreset.letter:
            format = isLandscape
                ? PdfPageFormat.letter.landscape
                : PdfPageFormat.letter;
            pad = 12;
            break;
          case ScanPageSizePreset.fitImage:
            const maxPt = 842.0;
            final scale = maxPt / math.max(w, h);
            format = PdfPageFormat(w * scale, h * scale, marginAll: 0);
            pad = 0;
            break;
        }

        doc.addPage(
          pw.Page(
            pageFormat: format,
            margin: pw.EdgeInsets.all(pad),
            build: (ctx) => pw.Center(
              child: pw.Image(img, fit: pw.BoxFit.contain),
            ),
          ),
        );
      }

      final pdfBytes = Uint8List.fromList(await doc.save());

      if (kIsWeb) {
        await FileSaver.instance.saveFile(
          name: stem,
          bytes: pdfBytes,
          ext: 'pdf',
          mimeType: MimeType.pdf,
        );
        if (!mounted) return;
        final webItem = MediaLibraryItem(
          id: 'web_scan_${DateTime.now().millisecondsSinceEpoch}',
          name: fullFileName,
          path: '',
          contentUri: '',
          mimeType: 'application/pdf',
          extension: 'pdf',
          sizeBytes: pdfBytes.length,
          dateModifiedMs: DateTime.now().millisecondsSinceEpoch,
          durationMs: 0,
          kind: MediaKind.pdf,
          isInIbadiaDownloads: true,
          webBytes: pdfBytes,
        );
        showTopForegroundNotice(
          context,
          message: t.scannerSavedNotice,
          textDirection: t.textDirection,
          icon: Icons.download_done_rounded,
        );
        Navigator.of(context).pop(webItem);
        return;
      }

      final saveRes = await MediaLibraryBridge.instance.saveFileToIbadiaDownloads(
        bytes: pdfBytes,
        fileName: fullFileName,
        mimeType: 'application/pdf',
        subfolder: IbadiaFolders.anyfile,
      );
      if (!mounted) return;
      if (!saveRes.saved) {
        showTopForegroundNotice(
          context,
          message: t.scannerExportFailed,
          textDirection: t.textDirection,
          icon: Icons.error_outline_rounded,
        );
        return;
      }

      await DocumentScannerBridge.instance.cleanupTempFiles();

      final savedName =
          saveRes.displayName.isNotEmpty ? saveRes.displayName : fullFileName;
      final createdItem = MediaLibraryItem(
        id: saveRes.path.isNotEmpty
            ? saveRes.path
            : 'scan_${DateTime.now().millisecondsSinceEpoch}',
        name: savedName,
        path: saveRes.path,
        contentUri: '',
        mimeType: 'application/pdf',
        extension: 'pdf',
        sizeBytes: pdfBytes.length,
        dateModifiedMs: DateTime.now().millisecondsSinceEpoch,
        durationMs: 0,
        kind: MediaKind.pdf,
        isInIbadiaDownloads: true,
      );
      if (!mounted) return;
      showTopForegroundNotice(
        context,
        message: t.scannerSavedNotice,
        textDirection: t.textDirection,
        icon: Icons.download_done_rounded,
      );
      Navigator.of(context).pop(createdItem);
    } catch (_) {
      if (mounted) {
        showTopForegroundNotice(
          context,
          message: t.scannerExportFailed,
          textDirection: t.textDirection,
          icon: Icons.error_outline_rounded,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _exportingPdf = false;
          _busyLabel = '';
        });
      }
    }
  }

  String _filterLabel(ScanFilterMode mode, AppStrings t) {
    switch (mode) {
      case ScanFilterMode.original:
        return t.scannerFilterOriginal;
      case ScanFilterMode.magicColor:
        return t.scannerFilterMagic;
      case ScanFilterMode.grayscale:
        return t.scannerFilterGray;
      case ScanFilterMode.bwDocument:
        return t.scannerFilterBw;
    }
  }

  IconData _flashIcon() {
    switch (_flashMode) {
      case FlashMode.off:
        return Icons.flash_off_rounded;
      case FlashMode.auto:
        return Icons.flash_auto_rounded;
      case FlashMode.always:
      case FlashMode.torch:
        return Icons.flash_on_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);

    return Directionality(
      textDirection: t.textDirection,
      child: PopScope(
        canPop: _stage != _ScannerStage.cropEdit,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _stage == _ScannerStage.cropEdit) {
            setState(() {
              _editingIndex = -1;
              _stage = _ScannerStage.review;
            });
          }
        },
        child: Scaffold(
          backgroundColor: _darkBg,
          body: Stack(
            children: [
              if (_stage == _ScannerStage.camera)
                _buildCameraStage(t)
              else if (_stage == _ScannerStage.cropEdit)
                _buildCropEditStage(t)
              else
                _buildReviewStage(t),
              if (_processingImport || _exportingPdf || _capturing)
                Container(
                  color: Colors.black54,
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: _cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _mint.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.8,
                            color: _mint,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _busyLabel.isNotEmpty
                              ? _busyLabel
                              : t.scannerProcessing,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCameraStage(AppStrings t) {
    final ctrl = _camCtrl;
    final hasQuad = _liveQuad != null && _liveQuad!.length == 4;

    return SafeArea(
      child: Column(
        children: [
          // Top Camera Controls Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () {
                    if (_pages.isNotEmpty) {
                      unawaited(_openReviewStage());
                    } else {
                      Navigator.of(context).pop();
                    }
                  },
                ),
                Expanded(
                  child: Text(
                    t.scannerTitle,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // Auto / Manual capture chip
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => setState(() {
                    _autoCapture = !_autoCapture;
                    _stableFrames = 0;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _autoCapture
                          ? _emerald.withValues(alpha: 0.9)
                          : Colors.white12,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _autoCapture ? _mint : Colors.white24,
                      ),
                    ),
                    child: Text(
                      _autoCapture
                          ? t.scannerAutoLabel
                          : t.scannerManualLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: Icon(_flashIcon(), color: Colors.white),
                  onPressed: _camReady ? _cycleFlash : null,
                ),
              ],
            ),
          ),

          // Live Preview + OpenCV Quad Overlay
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 10),
                color: Colors.black,
                child: _camError
                    ? _buildCameraFallback(t)
                    : !_camReady || ctrl == null
                        ? const Center(
                            child: CircularProgressIndicator(color: _mint),
                          )
                        : Stack(
                            fit: StackFit.expand,
                            children: [
                              Center(child: CameraPreview(ctrl)),
                              if (hasQuad)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _QuadOverlayPainter(
                                        quad: _liveQuad!,
                                        stableProgress: (_stableFrames /
                                                _stableFramesNeeded)
                                            .clamp(0.0, 1.0),
                                      ),
                                    ),
                                  ),
                                ),
                              if (_captureFlash)
                                Container(
                                  color: Colors.white.withValues(alpha: 0.55),
                                ),
                              Positioned(
                                bottom: 14,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.62,
                                      ),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: hasQuad
                                            ? _mint.withValues(alpha: 0.7)
                                            : Colors.white24,
                                      ),
                                    ),
                                    child: Text(
                                      hasQuad
                                          ? t.scannerHoldSteady
                                          : t.scannerAlignDoc,
                                      style: TextStyle(
                                        color: hasQuad ? _mint : Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
              ),
            ),
          ),

          // Bottom Camera Shutter & Navigation Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Gallery import shortcut
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => unawaited(_pickGalleryImages()),
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: Colors.white12,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: const Icon(
                      Icons.photo_library_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                ),

                // Main Shutter Button
                GestureDetector(
                  onTap: _camReady && !_capturing
                      ? () {
                          unawaited(HapticFeedback.lightImpact());
                          unawaited(_capturePhoto(replaceIndex: _retakeTargetIndex));
                        }
                      : null,
                  child: Container(
                    width: 74,
                    height: 74,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3.5),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _camReady ? Colors.white : Colors.white30,
                      ),
                    ),
                  ),
                ),

                // Pages Stack / Review shortcut
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _pages.isNotEmpty
                      ? () => unawaited(_openReviewStage())
                      : null,
                  child: Container(
                    width: 78,
                    height: 54,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: _pages.isNotEmpty ? _emerald : Colors.white10,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _pages.isNotEmpty ? _mint : Colors.white24,
                      ),
                    ),
                    child: _pages.isEmpty
                        ? const Icon(
                            Icons.description_outlined,
                            color: Colors.white38,
                            size: 24,
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(5),
                                child: Image.memory(
                                  _pages[_pages.length - 1].processedBytes,
                                  width: 26,
                                  height: 36,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${_pages.length}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraFallback(AppStrings t) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.no_photography_rounded,
              size: 46,
              color: Colors.white54,
            ),
            const SizedBox(height: 12),
            Text(
              t.scannerCameraUnavailable,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white38),
                  ),
                  onPressed: () => unawaited(_initCameraAndScanner()),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(t.scannerRetryBtn),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: _emerald),
                  onPressed: () => unawaited(_pickGalleryImages()),
                  icon: const Icon(Icons.photo_library_rounded, size: 18),
                  label: Text(t.scanMenuGallery),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCropEditStage(AppStrings t) {
    if (_editingIndex < 0 || _editingIndex >= _pages.length) {
      return const SizedBox.shrink();
    }
    final page = _pages[_editingIndex];
    final hasOpenCv = DocumentScannerBridge.instance.isNativeOpenCvSupported;
    final imgBytes = _editPreviewProcessed && _draftPreviewBytes != null
        ? _draftPreviewBytes!
        : page.sourceBytes;
    final imgW =
        (_editPreviewProcessed ? page.processedWidth : page.sourceWidth)
            .toDouble();
    final imgH =
        (_editPreviewProcessed ? page.processedHeight : page.sourceHeight)
            .toDouble();

    return SafeArea(
      child: Column(
        children: [
          // Top Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 10, 6),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  onPressed: () => setState(() {
                    _editingIndex = -1;
                    _stage = _ScannerStage.review;
                  }),
                ),
                Expanded(
                  child: Text(
                    t.scannerCropTitle,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (_draftQuarterTurns % 4 != 0 && !_editPreviewProcessed)
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: _emerald.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${(_draftQuarterTurns % 4) * 90}°',
                      style: const TextStyle(
                        color: _mint,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _emerald,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: _editBusy ? null : () => unawaited(_applyCropEdit()),
                  child: Text(t.scannerDoneEditBtn),
                ),
              ],
            ),
          ),

          // Interactive Crop Canvas / Filtered Preview
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(16),
              ),
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final boxSize = Size(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  final srcSize = Size(
                    imgW > 0 ? imgW : 1240,
                    imgH > 0 ? imgH : 1754,
                  );
                  final fitted = applyBoxFit(BoxFit.contain, srcSize, boxSize);
                  final dest = Alignment.center.inscribe(
                    fitted.destination,
                    Offset.zero & boxSize,
                  );
                  _lastImageRect = dest;

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (!_editPreviewProcessed && hasOpenCv)
                        ? (details) {
                            int closest = -1;
                            double bestDist = 42.0;
                            for (int i = 0; i < 4; i++) {
                              final pt = Offset(
                                dest.left + _draftCorners[i].dx * dest.width,
                                dest.top + _draftCorners[i].dy * dest.height,
                              );
                              final d = (details.localPosition - pt).distance;
                              if (d < bestDist) {
                                bestDist = d;
                                closest = i;
                              }
                            }
                            _activeCornerDrag = closest;
                          }
                        : null,
                    onPanUpdate: (!_editPreviewProcessed && hasOpenCv)
                        ? (details) {
                            if (_activeCornerDrag < 0 ||
                                _lastImageRect.width <= 0 ||
                                _lastImageRect.height <= 0) {
                              return;
                            }
                            final nx = ((details.localPosition.dx -
                                        _lastImageRect.left) /
                                    _lastImageRect.width)
                                .clamp(0.0, 1.0);
                            final ny = ((details.localPosition.dy -
                                        _lastImageRect.top) /
                                    _lastImageRect.height)
                                .clamp(0.0, 1.0);
                            setState(() {
                              _draftCorners[_activeCornerDrag] = Offset(nx, ny);
                            });
                          }
                        : null,
                    onPanEnd: (_) => _activeCornerDrag = -1,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fromRect(
                          rect: dest,
                          child: Image.memory(
                            imgBytes,
                            fit: BoxFit.fill,
                            gaplessPlayback: true,
                          ),
                        ),
                        if (!_editPreviewProcessed && hasOpenCv)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _CropQuadPainter(
                                  imageRect: dest,
                                  corners: _draftCorners,
                                ),
                              ),
                            ),
                          ),
                        if (_editBusy)
                          const Center(
                            child: CircularProgressIndicator(color: _mint),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),

          // Quick Edit Actions Row
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (hasOpenCv) ...[
                    _ScannerActionChip(
                      icon: Icons.crop_rounded,
                      label: t.scannerCropTitle,
                      active: !_editPreviewProcessed,
                      onTap: () =>
                          setState(() => _editPreviewProcessed = false),
                    ),
                    const SizedBox(width: 8),
                    _ScannerActionChip(
                      icon: Icons.auto_awesome_rounded,
                      label: t.scannerResetCropBtn,
                      onTap: () => setState(() {
                        _editPreviewProcessed = false;
                        _draftCorners =
                            List<Offset>.from(page.autoDetectedCorners);
                      }),
                    ),
                    const SizedBox(width: 8),
                    _ScannerActionChip(
                      icon: Icons.fullscreen_rounded,
                      label: t.scannerFullPageBtn,
                      onTap: () => setState(() {
                        _editPreviewProcessed = false;
                        _draftCorners =
                            List<Offset>.from(ScanQuadResult.fullQuad);
                      }),
                    ),
                    const SizedBox(width: 8),
                    _ScannerActionChip(
                      icon: Icons.rotate_right_rounded,
                      label: t.scannerRotateBtn,
                      onTap: () {
                        setState(() {
                          _draftQuarterTurns = (_draftQuarterTurns + 1) % 4;
                        });
                        if (_editPreviewProcessed) {
                          unawaited(_refreshEditPreview(showAfter: true));
                        }
                      },
                    ),
                  ],
                  if (page.fromCamera && hasOpenCv) ...[
                    const SizedBox(width: 8),
                    _ScannerActionChip(
                      icon: Icons.camera_alt_rounded,
                      label: t.scannerRetakeBtn,
                      onTap: () async {
                        _retakeTargetIndex = _editingIndex;
                        _editingIndex = -1;
                        await _openCameraStage();
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Filters Strip (shared OpenCV engine for Camera & Gallery)
          if (hasOpenCv)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              color: _cardBg,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final mode in ScanFilterMode.values) ...[
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              selected: _draftFilter == mode,
                              label: Text(_filterLabel(mode, t)),
                              labelStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _draftFilter == mode
                                    ? Colors.black
                                    : Colors.white,
                              ),
                              selectedColor: _mint,
                              backgroundColor: Colors.white12,
                              side: BorderSide.none,
                              onSelected: (_) {
                                setState(() => _draftFilter = mode);
                                unawaited(_refreshEditPreview(showAfter: true));
                              },
                            ),
                          ),
                        ],
                        if (_pages.length > 1)
                          TextButton.icon(
                            onPressed: _editBusy
                                ? null
                                : () => unawaited(
                                      _applyFilterToAll(_draftFilter),
                                    ),
                            icon: const Icon(
                              Icons.done_all_rounded,
                              size: 16,
                              color: _mint,
                            ),
                            label: Text(
                              t.scannerApplyAllBtn,
                              style: const TextStyle(
                                color: _mint,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReviewStage(AppStrings t) {
    final hasOpenCv = DocumentScannerBridge.instance.isNativeOpenCvSupported;
    return SafeArea(
      child: Column(
        children: [
          // Top Review Header
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.scannerReviewTitle,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (_pages.isNotEmpty)
                        Text(
                          t.scannerPagesBadge(_pages.length),
                          style: const TextStyle(
                            color: _mint,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
                if (hasOpenCv && _pages.isNotEmpty)
                  IconButton(
                    tooltip: t.scannerApplyAllBtn,
                    icon: const Icon(
                      Icons.auto_fix_high_rounded,
                      color: _mint,
                    ),
                    onPressed: () => _showBatchFilterSheet(t),
                  ),
              ],
            ),
          ),

          if (!hasOpenCv)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _emerald.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _mint.withValues(alpha: 0.3)),
              ),
              child: Text(
                t.scannerWebFallbackNotice,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11.5,
                ),
              ),
            ),

          if (_pages.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: Row(
                children: [
                  const Icon(
                    Icons.drag_indicator_rounded,
                    size: 15,
                    color: Colors.white54,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      t.scannerDragHint,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Reorderable Pages List
          Expanded(
            child: _pages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.document_scanner_outlined,
                            size: 52,
                            color: Colors.white38,
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            alignment: WrapAlignment.center,
                            children: [
                              if (hasOpenCv)
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: _emerald,
                                  ),
                                  onPressed: () =>
                                      unawaited(_openCameraStage()),
                                  icon: const Icon(
                                    Icons.document_scanner_rounded,
                                    size: 18,
                                  ),
                                  label: Text(t.scanMenuCamera),
                                ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: const BorderSide(color: Colors.white38),
                                ),
                                onPressed: () =>
                                    unawaited(_pickGalleryImages()),
                                icon: const Icon(
                                  Icons.photo_library_rounded,
                                  size: 18,
                                ),
                                label: Text(t.scanMenuGallery),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    itemCount: _pages.length,
                    onReorder: (oldIndex, newIndex) {
                      setState(() {
                        if (newIndex > oldIndex) newIndex -= 1;
                        final moved = _pages.removeAt(oldIndex);
                        _pages.insert(newIndex, moved);
                      });
                    },
                    itemBuilder: (ctx, idx) {
                      final p = _pages[idx];
                      return Container(
                        key: ValueKey(p.id),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: _cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            // Drag handle
                            ReorderableDragStartListener(
                              index: idx,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 16,
                                ),
                                child: Icon(
                                  Icons.drag_handle_rounded,
                                  color: Colors.white38,
                                ),
                              ),
                            ),
                            // Processed thumbnail
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: hasOpenCv
                                  ? () => _openCropEditor(idx)
                                  : null,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(
                                  p.processedBytes,
                                  width: 58,
                                  height: 78,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            // Metadata
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${idx + 1} / ${_pages.length}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _filterLabel(p.filter, t),
                                    style: const TextStyle(
                                      color: _mint,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${p.processedWidth} × ${p.processedHeight}',
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            // Edit / Crop / Filter button
                            if (hasOpenCv)
                              IconButton(
                                tooltip: t.scannerCropTitle,
                                icon: const Icon(
                                  Icons.tune_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                                onPressed: () => _openCropEditor(idx),
                              ),
                            // Delete page button
                            IconButton(
                              tooltip: t.pdfLayerDelete,
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFFCA5A5),
                                size: 20,
                              ),
                              onPressed: () {
                                setState(() => _pages.removeAt(idx));
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),

          // Bottom Export Dock
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
            decoration: BoxDecoration(
              color: _cardBg,
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Page Size Presets
                Row(
                  children: [
                    Text(
                      t.scannerPageSizeLabel,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _pageSizeChip(
                              ScanPageSizePreset.a4,
                              t.scannerSizeA4,
                            ),
                            const SizedBox(width: 6),
                            _pageSizeChip(
                              ScanPageSizePreset.letter,
                              t.scannerSizeLetter,
                            ),
                            const SizedBox(width: 6),
                            _pageSizeChip(
                              ScanPageSizePreset.fitImage,
                              t.scannerSizeFit,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Add Page + Create PDF Buttons
                Row(
                  children: [
                    if (hasOpenCv)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white30),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                        ),
                        onPressed: () => unawaited(_openCameraStage()),
                        icon: const Icon(Icons.add_a_photo_rounded, size: 17),
                        label: Text(
                          t.scannerAddPageBtn,
                          style: const TextStyle(fontSize: 12),
                        ),
                      )
                    else
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white30),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                        ),
                        onPressed: () => unawaited(_pickGalleryImages()),
                        icon: const Icon(
                          Icons.add_photo_alternate_rounded,
                          size: 17,
                        ),
                        label: Text(
                          t.scannerAddPageBtn,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    if (hasOpenCv) ...[
                      const SizedBox(width: 6),
                      IconButton.outlined(
                        style: IconButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white30),
                        ),
                        tooltip: t.scanMenuGallery,
                        icon: const Icon(
                          Icons.add_photo_alternate_rounded,
                          size: 19,
                        ),
                        onPressed: () => unawaited(_pickGalleryImages()),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _emerald,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: _pages.isEmpty || _exportingPdf
                            ? null
                            : () => unawaited(_exportPdf()),
                        icon: const Icon(Icons.picture_as_pdf_rounded, size: 19),
                        label: Text(
                          t.scannerCreatePdfBtn,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pageSizeChip(ScanPageSizePreset preset, String label) {
    final selected = _pageSizePreset == preset;
    return ChoiceChip(
      selected: selected,
      label: Text(label),
      labelStyle: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: selected ? Colors.black : Colors.white,
      ),
      selectedColor: _mint,
      backgroundColor: Colors.white12,
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _pageSizePreset = preset),
    );
  }

  Future<void> _showBatchFilterSheet(AppStrings t) async {
    final picked = await showModalBottomSheet<ScanFilterMode>(
      context: context,
      backgroundColor: _cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.scannerApplyAllBtn,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                for (final mode in ScanFilterMode.values)
                  ListTile(
                    leading: const Icon(
                      Icons.auto_fix_high_rounded,
                      color: _mint,
                    ),
                    title: Text(
                      _filterLabel(mode, t),
                      style: const TextStyle(color: Colors.white),
                    ),
                    onTap: () => Navigator.pop(ctx, mode),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      await _applyFilterToAll(picked);
    }
  }
}

class _ScannerActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ScannerActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF047857) : Colors.white12,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active ? const Color(0xFF6EE7B7) : Colors.white24,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: Colors.white),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuadOverlayPainter extends CustomPainter {
  final List<Offset> quad;
  final double stableProgress;

  _QuadOverlayPainter({
    required this.quad,
    required this.stableProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (quad.length != 4) return;
    final pts = [
      Offset(quad[0].dx * size.width, quad[0].dy * size.height),
      Offset(quad[1].dx * size.width, quad[1].dy * size.height),
      Offset(quad[2].dx * size.width, quad[2].dy * size.height),
      Offset(quad[3].dx * size.width, quad[3].dy * size.height),
    ];
    final path = Path()
      ..moveTo(pts[0].dx, pts[0].dy)
      ..lineTo(pts[1].dx, pts[1].dy)
      ..lineTo(pts[2].dx, pts[2].dy)
      ..lineTo(pts[3].dx, pts[3].dy)
      ..close();

    final strokeColor = Color.lerp(
      const Color(0xFF6EE7B7),
      const Color(0xFF22C55E),
      stableProgress,
    )!;

    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor.withValues(alpha: 0.16 + 0.12 * stableProgress)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor
        ..strokeWidth = 2.8 + stableProgress * 1.4
        ..style = PaintingStyle.stroke,
    );
    final dotPaint = Paint()..color = strokeColor;
    for (final p in pts) {
      canvas.drawCircle(p, 5.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _QuadOverlayPainter oldDelegate) => true;
}

class _CropQuadPainter extends CustomPainter {
  final Rect imageRect;
  final List<Offset> corners;

  _CropQuadPainter({
    required this.imageRect,
    required this.corners,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (corners.length != 4 || imageRect.isEmpty) return;
    final pts = [
      Offset(
        imageRect.left + corners[0].dx * imageRect.width,
        imageRect.top + corners[0].dy * imageRect.height,
      ),
      Offset(
        imageRect.left + corners[1].dx * imageRect.width,
        imageRect.top + corners[1].dy * imageRect.height,
      ),
      Offset(
        imageRect.left + corners[2].dx * imageRect.width,
        imageRect.top + corners[2].dy * imageRect.height,
      ),
      Offset(
        imageRect.left + corners[3].dx * imageRect.width,
        imageRect.top + corners[3].dy * imageRect.height,
      ),
    ];

    final quadPath = Path()
      ..moveTo(pts[0].dx, pts[0].dy)
      ..lineTo(pts[1].dx, pts[1].dy)
      ..lineTo(pts[2].dx, pts[2].dy)
      ..lineTo(pts[3].dx, pts[3].dy)
      ..close();

    // Dim outside area
    final outer = Path()..addRect(Offset.zero & size);
    final mask = Path.combine(PathOperation.difference, outer, quadPath);
    canvas.drawPath(
      mask,
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );

    canvas.drawPath(
      quadPath,
      Paint()
        ..color = const Color(0xFF6EE7B7)
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke,
    );

    final handleFill = Paint()..color = const Color(0xFF047857);
    final handleRing = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    for (final p in pts) {
      canvas.drawCircle(p, 11, handleFill);
      canvas.drawCircle(p, 11, handleRing);
    }
  }

  @override
  bool shouldRepaint(covariant _CropQuadPainter oldDelegate) => true;
}
