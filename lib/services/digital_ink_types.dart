enum WhiteboardLanguage {
  arabic,
  arabiMalayalam,
  malayalam,
  english;

  String get bcp47Tag {
    switch (this) {
      case WhiteboardLanguage.arabic:
        return 'ar';
      case WhiteboardLanguage.arabiMalayalam:
        return 'ur';
      case WhiteboardLanguage.malayalam:
        return 'ml';
      case WhiteboardLanguage.english:
        return 'en';
    }
  }

  String get nativeLabel {
    switch (this) {
      case WhiteboardLanguage.arabic:
        return 'العربية';
      case WhiteboardLanguage.arabiMalayalam:
        return 'അറബി മലയാളം';
      case WhiteboardLanguage.malayalam:
        return 'മലയാളം';
      case WhiteboardLanguage.english:
        return 'English';
    }
  }

  bool get isRtl =>
      this == WhiteboardLanguage.arabic ||
      this == WhiteboardLanguage.arabiMalayalam;
}

class InkPoint {
  final double x;
  final double y;
  final int t;

  const InkPoint(this.x, this.y, this.t);
}

class InkStrokeData {
  final List<InkPoint> points;

  const InkStrokeData(this.points);
}

enum DigitalInkModelStatus {
  unknown,
  notDownloaded,
  downloading,
  ready,
  unsupportedOnWeb,
  error,
}

enum InkRecognitionSource {
  none,
  mlKitOffline,
  cloudHandwritingApi,
}

class DigitalInkDownloadOutcome {
  final DigitalInkModelStatus status;
  final String? errorMessage;

  const DigitalInkDownloadOutcome({
    required this.status,
    this.errorMessage,
  });
}

class InkRecognitionOutcome {
  final List<String> candidates;
  final InkRecognitionSource source;
  final String? errorMessage;

  const InkRecognitionOutcome({
    required this.candidates,
    this.source = InkRecognitionSource.none,
    this.errorMessage,
  });
}
