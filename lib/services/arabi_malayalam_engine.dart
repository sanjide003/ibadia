import 'dart:math' as math;

class ArabiMalayalamOptions {
  final bool useArabicIndicDigits;
  final bool useArabicFa;

  const ArabiMalayalamOptions({
    this.useArabicIndicDigits = false,
    this.useArabicFa = false,
  });
}

class _VowelParts {
  final String diacritic;
  final String extension;

  const _VowelParts({
    required this.diacritic,
    required this.extension,
  });
}

class _ConsonantDef {
  final String base;
  final bool aspirated;

  const _ConsonantDef({
    required this.base,
    required this.aspirated,
  });
}

class ArabiMalayalamKeyDef {
  final String label;
  final String value;
  final bool isDiacritic;

  const ArabiMalayalamKeyDef({
    required this.label,
    required this.value,
    this.isDiacritic = false,
  });
}

class ArabiMalayalamEditResult {
  final String text;
  final int cursorOffset;

  const ArabiMalayalamEditResult({
    required this.text,
    required this.cursorOffset,
  });
}

class ArabiMalayalamEngine {
  ArabiMalayalamEngine._();

  static const String fatha = '\u064E';
  static const String kasra = '\u0650';
  static const String damma = '\u064F';
  static const String shortE = '\u065A';
  static const String shortO = '\u0657';
  static const String sukun = '\u0652';
  static const String shadda = '\u0651';

  static const String alif = '\u0627';
  static const String alifMadda = '\u0622';
  static const String yeh = '\u064A';
  static const String waw = '\u0648';
  static const String doachashmeeHe = '\u06BE';

  static const Set<String> aspiratedBases = {
    '\u06A9', // ک
    '\u06AF', // گ
    '\u0686', // چ
    '\u062C', // ج
    '\u068A', // ڊ
    '\u0697', // ڗ
    '\u062A', // ت
    '\u062F', // د
    '\u067E', // پ
    '\u0628', // ب
  };

  static const Map<String, String> _independentVowels = {
    '\u0D05': '\u0627\u064E', // അ -> اَ
    '\u0D06': '\u0622', // ആ -> آ
    '\u0D07': '\u0627\u0650', // ഇ -> اِ
    '\u0D08': '\u0627\u0650\u064A\u0652', // ഈ -> اِيْ
    '\u0D09': '\u0627\u064F', // ഉ -> اُ
    '\u0D0A': '\u0627\u064F\u0648\u0652', // ഊ -> اُوْ
    '\u0D0B': '\u0694\u0652', // ഋ -> ڔْ
    '\u0D0E': '\u0627\u065A', // എ -> اٚ
    '\u0D0F': '\u0627\u065A\u064A\u0652', // ഏ -> اٚيْ
    '\u0D10': '\u0627\u064E\u064A\u0652', // ഐ -> اَيْ
    '\u0D12': '\u0627\u0657', // ഒ -> اٗ
    '\u0D13': '\u0627\u0657\u0648\u0652', // ഓ -> اٗوْ
    '\u0D14': '\u0627\u064E\u0648\u0652', // ഔ -> اَوْ
  };

  static const _VowelParts _inherentVowel = _VowelParts(
    diacritic: '\u064E',
    extension: '',
  );

  static const _VowelParts _viramaVowel = _VowelParts(
    diacritic: '\u0652',
    extension: '',
  );

  static const Map<String, _VowelParts> _dependentVowels = {
    '\u0D3E': _VowelParts(diacritic: '\u064E', extension: '\u0627'), // ാ
    '\u0D3F': _VowelParts(diacritic: '\u0650', extension: ''), // ി
    '\u0D40': _VowelParts(diacritic: '\u0650', extension: '\u064A\u0652'), // ീ
    '\u0D41': _VowelParts(diacritic: '\u064F', extension: ''), // ു
    '\u0D42': _VowelParts(diacritic: '\u064F', extension: '\u0648\u0652'), // ൂ
    '\u0D43': _VowelParts(diacritic: '\u0652', extension: '\u0694\u0652'), // ൃ
    '\u0D46': _VowelParts(diacritic: '\u065A', extension: ''), // െ
    '\u0D47': _VowelParts(diacritic: '\u065A', extension: '\u064A\u0652'), // േ
    '\u0D48': _VowelParts(diacritic: '\u064E', extension: '\u064A\u0652'), // ൈ
    '\u0D4A': _VowelParts(diacritic: '\u0657', extension: ''), // ൊ
    '\u0D4B': _VowelParts(diacritic: '\u0657', extension: '\u0648\u0652'), // ോ
    '\u0D57': _VowelParts(diacritic: '\u064E', extension: '\u0648\u0652'), // ൗ
    '\u0D4C': _VowelParts(diacritic: '\u064E', extension: '\u0648\u0652'), // ൌ
    '\u0D4D': _viramaVowel, // ്
  };

  static const Map<String, _ConsonantDef> _consonants = {
    // Ka-varga
    '\u0D15': _ConsonantDef(base: '\u06A9', aspirated: false), // ക
    '\u0D16': _ConsonantDef(base: '\u06A9', aspirated: true), // ഖ
    '\u0D17': _ConsonantDef(base: '\u06AF', aspirated: false), // ഗ
    '\u0D18': _ConsonantDef(base: '\u06AF', aspirated: true), // ഘ
    '\u0D19': _ConsonantDef(base: '\u063A', aspirated: false), // ങ
    // Cha-varga
    '\u0D1A': _ConsonantDef(base: '\u0686', aspirated: false), // ച
    '\u0D1B': _ConsonantDef(base: '\u0686', aspirated: true), // ഛ
    '\u0D1C': _ConsonantDef(base: '\u062C', aspirated: false), // ജ
    '\u0D1D': _ConsonantDef(base: '\u062C', aspirated: true), // ഝ
    '\u0D1E': _ConsonantDef(base: '\u06BF', aspirated: false), // ഞ
    // Ta-varga (Retroflex)
    '\u0D1F': _ConsonantDef(base: '\u068A', aspirated: false), // ട
    '\u0D20': _ConsonantDef(base: '\u068A', aspirated: true), // ഠ
    '\u0D21': _ConsonantDef(base: '\u0697', aspirated: false), // ഡ
    '\u0D22': _ConsonantDef(base: '\u0697', aspirated: true), // ഢ
    '\u0D23': _ConsonantDef(base: '\u06B9', aspirated: false), // ണ
    // Tha-varga (Dental)
    '\u0D24': _ConsonantDef(base: '\u062A', aspirated: false), // ത
    '\u0D25': _ConsonantDef(base: '\u062A', aspirated: true), // ഥ
    '\u0D26': _ConsonantDef(base: '\u062F', aspirated: false), // ദ
    '\u0D27': _ConsonantDef(base: '\u062F', aspirated: true), // ധ
    '\u0D28': _ConsonantDef(base: '\u0646', aspirated: false), // ന
    // Pa-varga
    '\u0D2A': _ConsonantDef(base: '\u067E', aspirated: false), // പ
    '\u0D2B': _ConsonantDef(base: '\u067E', aspirated: true), // ഫ
    '\u0D2C': _ConsonantDef(base: '\u0628', aspirated: false), // ബ
    '\u0D2D': _ConsonantDef(base: '\u0628', aspirated: true), // ഭ
    '\u0D2E': _ConsonantDef(base: '\u0645', aspirated: false), // മ
    // Semi-vowels
    '\u0D2F': _ConsonantDef(base: '\u064A', aspirated: false), // യ
    '\u0D30': _ConsonantDef(base: '\u0694', aspirated: false), // ര
    '\u0D32': _ConsonantDef(base: '\u0644', aspirated: false), // ല
    '\u0D35': _ConsonantDef(base: '\u0648', aspirated: false), // വ
    // Sibilants & Aspirate
    '\u0D36': _ConsonantDef(base: '\u0634', aspirated: false), // ശ
    '\u0D37': _ConsonantDef(base: '\u06FA', aspirated: false), // ഷ
    '\u0D38': _ConsonantDef(base: '\u0633', aspirated: false), // സ
    '\u0D39': _ConsonantDef(base: '\u0647', aspirated: false), // ഹ
    // Dravidian Consonants
    '\u0D33': _ConsonantDef(base: '\u0636', aspirated: false), // ള
    '\u0D34': _ConsonantDef(base: '\u0698', aspirated: false), // ഴ
    '\u0D31': _ConsonantDef(base: '\u0631', aspirated: false), // റ
  };

  static const Map<String, String> _chillus = {
    '\u0D7A': '\u06B9\u0652', // ൺ -> ڹْ
    '\u0D7B': '\u0646\u0652', // ൻ -> نْ
    '\u0D7C': '\u0694\u0652', // ർ -> ڔْ
    '\u0D7D': '\u0644\u0652', // ൽ -> لْ
    '\u0D7E': '\u0636\u0652', // ൾ -> ضْ
    '\u0D7F': '\u06A9\u0652', // ൿ -> کْ
  };

  static const Map<String, String> _anusvaraVisarga = {
    '\u0D02': '\u0645\u0652', // ം -> مْ
    '\u0D03': '\u0647\u0652', // ഃ -> هْ
  };

  static const List<String> arabicIndicDigits = [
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

  // Layer 1: Primary Arabi-Malayalam Keyboard
  static const List<ArabiMalayalamKeyDef> layer1DiacriticBar = [
    ArabiMalayalamKeyDef(label: 'ـَ', value: '\u064E', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـِ', value: '\u0650', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـُ', value: '\u064F', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـٚ', value: '\u065A', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـٗ', value: '\u0657', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـْ', value: '\u0652', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـّ', value: '\u0651', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ا', value: 'ا'),
    ArabiMalayalamKeyDef(label: 'آ', value: 'آ'),
    ArabiMalayalamKeyDef(label: 'ي', value: 'ي'),
    ArabiMalayalamKeyDef(label: 'و', value: 'و'),
    ArabiMalayalamKeyDef(label: 'ء', value: 'ء'),
  ];

  static const List<List<String>> layer1ConsonantRows = [
    // Row 1 (ക വർഗ്ഗം)
    ['ک', 'کھ', 'گ', 'گھ', 'غ'],
    // Row 2 (ച വർഗ്ഗം — MUST include چھ)
    ['چ', 'چھ', 'ج', 'جھ', 'ڿ'],
    // Row 3 (ട വർഗ്ഗം)
    ['ڊ', 'ڊھ', 'ڗ', 'ڗھ', 'ڹ'],
    // Row 4 (ത വർഗ്ഗം)
    ['ت', 'تھ', 'د', 'دھ', 'ن'],
    // Row 5 (പ വർഗ്ഗം)
    ['پ', 'پھ', 'ب', 'بھ', 'م'],
    // Row 6 (മധ്യമങ്ങൾ + ശ)
    ['ي', 'ڔ', 'ل', 'و', 'ش'],
    // Row 7 (ഊഷ്മാക്കൾ + ദ്രാവിഡം)
    ['ۺ', 'س', 'ه', 'ض', 'ژ', 'ر'],
  ];

  // Layer 2: Original Arabic Letters, Tanween & Numerals
  static const List<String> layer2ArabicLetters = [
    'ث',
    'ح',
    'خ',
    'ذ',
    'ز',
    'ص',
    'ط',
    'ظ',
    'ع',
    'ف',
    'ق',
    'ة',
    'ى',
    'ك',
    'أ',
    'إ',
    'ؤ',
    'ئ',
    'لا',
  ];

  static const List<ArabiMalayalamKeyDef> layer2TanweenAndMarks = [
    ArabiMalayalamKeyDef(label: 'ـً', value: '\u064B', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـٍ', value: '\u064D', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـٌ', value: '\u064C', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـٰ', value: '\u0670', isDiacritic: true),
    ArabiMalayalamKeyDef(label: 'ـٓ', value: '\u0653', isDiacritic: true),
  ];

  static String _emitConsonant(
    String base,
    bool aspirated,
    bool shaddaMark,
    _VowelParts vowelObj,
  ) {
    final buf = StringBuffer()..write(base);
    if (shaddaMark) buf.write(shadda);
    buf.write(vowelObj.diacritic);
    if (aspirated) buf.write(doachashmeeHe);
    buf.write(vowelObj.extension);
    return buf.toString();
  }

  static String _normalizeInput(String input) {
    return input
        .replaceAll('\u0D23\u0D4D\u200D', '\u0D7A')
        .replaceAll('\u0D28\u0D4D\u200D', '\u0D7B')
        .replaceAll('\u0D30\u0D4D\u200D', '\u0D7C')
        .replaceAll('\u0D32\u0D4D\u200D', '\u0D7D')
        .replaceAll('\u0D33\u0D4D\u200D', '\u0D7E')
        .replaceAll('\u200D', '')
        .replaceAll('\u200C', '')
        .replaceAll('\u0D46\u0D3E', '\u0D4A')
        .replaceAll('\u0D47\u0D3E', '\u0D4B');
  }

  static ({_VowelParts vowel, int nextIndex}) _consumeFollowingVowel(
    List<String> chars,
    int idxAfterConsonant,
  ) {
    if (idxAfterConsonant < chars.length) {
      final v = _dependentVowels[chars[idxAfterConsonant]];
      if (v != null) {
        return (vowel: v, nextIndex: idxAfterConsonant + 1);
      }
    }
    return (vowel: _inherentVowel, nextIndex: idxAfterConsonant);
  }

  static _ConsonantDef? _getConsonantDef(
    String? ch,
    ArabiMalayalamOptions options,
  ) {
    if (ch == null) return null;
    if (ch == '\u0D2B' && options.useArabicFa) {
      return const _ConsonantDef(base: '\u0641', aspirated: false);
    }
    return _consonants[ch];
  }

  static String transliterate(
    String rawInput, {
    ArabiMalayalamOptions options = const ArabiMalayalamOptions(),
  }) {
    if (rawInput.isEmpty) return '';
    final normalized = _normalizeInput(rawInput);
    final chars = normalized.runes.map(String.fromCharCode).toList();
    final out = StringBuffer();
    int i = 0;

    while (i < chars.length) {
      final ch = chars[i];
      final next1 = i + 1 < chars.length ? chars[i + 1] : null;
      final next2 = i + 2 < chars.length ? chars[i + 2] : null;

      // 3. Special Conjuncts (checked BEFORE generic rules)
      // റ്റ (റ + ് + റ)
      if (ch == '\u0D31' && next1 == '\u0D4D' && next2 == '\u0D31') {
        final res = _consumeFollowingVowel(chars, i + 3);
        out.write(_emitConsonant('\u0694', false, true, res.vowel));
        i = res.nextIndex;
        continue;
      }

      // ന്റ (ന + ് + റ OR ൻ + ് + റ)
      if ((ch == '\u0D28' || ch == '\u0D7B') &&
          next1 == '\u0D4D' &&
          next2 == '\u0D31') {
        final res = _consumeFollowingVowel(chars, i + 3);
        out.write('\u0646\u0652');
        out.write(_emitConsonant('\u0694', false, false, res.vowel));
        i = res.nextIndex;
        continue;
      }

      // ക്ഷ (ക + ് + ഷ)
      if (ch == '\u0D15' && next1 == '\u0D4D' && next2 == '\u0D37') {
        final res = _consumeFollowingVowel(chars, i + 3);
        out.write('\u06A9\u0652');
        out.write(_emitConsonant('\u06FA', false, false, res.vowel));
        i = res.nextIndex;
        continue;
      }

      // 4. Gemination / Shadda Rule & General Consonant Rule
      final c1 = _getConsonantDef(ch, options);
      if (c1 != null) {
        if (next1 == '\u0D4D' && next2 != null) {
          final c2 = _getConsonantDef(next2, options);
          if (c2 != null && !c1.aspirated && c1.base == c2.base) {
            final res = _consumeFollowingVowel(chars, i + 3);
            out.write(_emitConsonant(c2.base, c2.aspirated, true, res.vowel));
            i = res.nextIndex;
            continue;
          }
        }

        final res = _consumeFollowingVowel(chars, i + 1);
        out.write(_emitConsonant(c1.base, c1.aspirated, false, res.vowel));
        i = res.nextIndex;
        continue;
      }

      // 6. Independent Vowels, Chillus, Anusvara, Visarga
      final ind = _independentVowels[ch];
      if (ind != null) {
        out.write(ind);
        i++;
        continue;
      }
      final av = _anusvaraVisarga[ch];
      if (av != null) {
        out.write(av);
        i++;
        continue;
      }
      final chillu = _chillus[ch];
      if (chillu != null) {
        out.write(chillu);
        i++;
        continue;
      }

      if (ch == ',') {
        out.write('\u060C');
        i++;
        continue;
      }
      if (ch == '?') {
        out.write('\u061F');
        i++;
        continue;
      }

      final code = ch.runes.first;
      if (code >= 0x30 && code <= 0x39) {
        final d = code - 0x30;
        out.write(options.useArabicIndicDigits ? arabicIndicDigits[d] : '$d');
        i++;
        continue;
      }
      if (code >= 0x0D66 && code <= 0x0D6F) {
        final d = code - 0x0D66;
        out.write(options.useArabicIndicDigits ? arabicIndicDigits[d] : '$d');
        i++;
        continue;
      }

      out.write(ch);
      i++;
    }

    return out.toString();
  }

  static bool _isCombiningMark(int code) {
    return (code >= 0x0610 && code <= 0x061A) ||
        (code >= 0x064B && code <= 0x065F) ||
        code == 0x0670 ||
        (code >= 0x06D6 && code <= 0x06ED) ||
        (code >= 0x08D3 && code <= 0x08FF);
  }

  static bool _isArabicBase(int code) {
    return (code >= 0x0620 && code <= 0x064A) ||
        (code >= 0x066E && code <= 0x06D5 && code != 0x0670) ||
        (code >= 0x06EE && code <= 0x06FF) ||
        (code >= 0x0750 && code <= 0x077F) ||
        (code >= 0x08A0 && code <= 0x08CF);
  }

  static String _mergeDiacriticIntoMarks(String existingMarks, String mark) {
    final existing = existingMarks.runes.map(String.fromCharCode).toList();
    final hasShadda = existing.contains(shadda);
    final nonShadda = existing.where((m) => m != shadda).toList();

    if (mark == shadda) {
      return '${hasShadda ? '' : shadda}${nonShadda.join()}';
    }
    if (nonShadda.length == 1 && nonShadda.first == mark) {
      return hasShadda ? shadda : '';
    }
    return '${hasShadda ? shadda : ''}$mark';
  }

  /// Smart Diacritic Insertion for manual typing at [cursorOffset].
  static ArabiMalayalamEditResult insertSmartDiacriticAtCursor(
    String text,
    int cursorOffset,
    String mark,
  ) {
    final safeCursor = cursorOffset.clamp(0, text.length);
    final before = text.substring(0, safeCursor);
    final after = text.substring(safeCursor);

    if (before.isEmpty) {
      return ArabiMalayalamEditResult(
        text: '$mark$after',
        cursorOffset: mark.length,
      );
    }

    // Check if character immediately before cursor is `ھ` (\u06BE)
    if (before.endsWith(doachashmeeHe)) {
      final beforeHe = before.substring(0, before.length - 1);
      int idx = beforeHe.length;
      while (idx > 0 && _isCombiningMark(beforeHe.codeUnitAt(idx - 1))) {
        idx--;
      }
      if (idx > 0) {
        final baseChar = beforeHe.substring(idx - 1, idx);
        if (aspiratedBases.contains(baseChar)) {
          final existingMarks = beforeHe.substring(idx);
          final nextMarks = _mergeDiacriticIntoMarks(existingMarks, mark);
          final updatedBefore =
              '${beforeHe.substring(0, idx)}$nextMarks$doachashmeeHe';
          return ArabiMalayalamEditResult(
            text: '$updatedBefore$after',
            cursorOffset: updatedBefore.length,
          );
        }
      }
    }

    // Check normal Arabic base letter cluster before cursor
    int idx = before.length;
    while (idx > 0 && _isCombiningMark(before.codeUnitAt(idx - 1))) {
      idx--;
    }
    if (idx > 0) {
      final baseChar = before.substring(idx - 1, idx);
      final code = baseChar.runes.first;
      if (_isArabicBase(code) && baseChar != doachashmeeHe) {
        final existingMarks = before.substring(idx);
        final nextMarks = _mergeDiacriticIntoMarks(existingMarks, mark);
        final updatedBefore = '${before.substring(0, idx)}$nextMarks';
        return ArabiMalayalamEditResult(
          text: '$updatedBefore$after',
          cursorOffset: updatedBefore.length,
        );
      }
    }

    return ArabiMalayalamEditResult(
      text: '$before$mark$after',
      cursorOffset: before.length + mark.length,
    );
  }

  static ArabiMalayalamEditResult insertTextAtCursor(
    String text,
    int cursorOffset,
    String insertion,
  ) {
    final safeCursor = cursorOffset.clamp(0, text.length);
    final before = text.substring(0, safeCursor);
    final after = text.substring(safeCursor);
    final updated = '$before$insertion$after';
    return ArabiMalayalamEditResult(
      text: updated,
      cursorOffset: before.length + insertion.length,
    );
  }

  static ArabiMalayalamEditResult backspaceAtCursor(
    String text,
    int cursorOffset,
  ) {
    final safeCursor = cursorOffset.clamp(0, text.length);
    if (safeCursor == 0) {
      return ArabiMalayalamEditResult(text: text, cursorOffset: 0);
    }
    final before = text.substring(0, safeCursor);
    final after = text.substring(safeCursor);
    final runes = before.runes.toList();
    if (runes.isNotEmpty) {
      runes.removeLast();
    }
    final nextBefore = String.fromCharCodes(runes);
    return ArabiMalayalamEditResult(
      text: '$nextBefore$after',
      cursorOffset: math.max(0, nextBefore.length),
    );
  }
}
