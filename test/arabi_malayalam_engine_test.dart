import 'package:flutter_test/flutter_test.dart';
import 'package:ibadia/services/arabi_malayalam_engine.dart';
import 'package:ibadia/services/arabic_harakat_helper.dart';

void main() {
  group('ArabiMalayalamEngine mandatory transliteration tests', () {
    test('all 14 mandatory test cases match exact Unicode code points', () {
      const cases = <(String, String)>[
        ('മലയാളം', '\u0645\u064E\u0644\u064E\u064A\u064E\u0627\u0636\u064E\u0645\u0652'),
        ('അറബിമലയാളം', '\u0627\u064E\u0631\u064E\u0628\u0650\u0645\u064E\u0644\u064E\u064A\u064E\u0627\u0636\u064E\u0645\u0652'),
        ('അമ്മ', '\u0627\u064E\u0645\u0651\u064E'),
        ('പള്ളി', '\u067E\u064E\u0636\u0651\u0650'),
        ('കേരളം', '\u06A9\u065A\u064A\u0652\u0694\u064E\u0636\u064E\u0645\u0652'),
        ('എന്റെ', '\u0627\u065A\u0646\u0652\u0694\u065A'),
        ('അക്ഷരം', '\u0627\u064E\u06A9\u0652\u06FA\u064E\u0694\u064E\u0645\u0652'),
        ('വീട്', '\u0648\u0650\u064A\u0652\u068A\u0652'),
        ('ദുഃഖം', '\u062F\u064F\u0647\u0652\u06A9\u064E\u06BE\u0645\u0652'),
        ('ഭക്തി', '\u0628\u064E\u06BE\u06A9\u0652\u062A\u0650'),
        ('ഫലം', '\u067E\u064E\u06BE\u0644\u064E\u0645\u0652'),
        ('ഖാദിം', '\u06A9\u064E\u06BE\u0627\u062F\u0650\u0645\u0652'),
        ('ബുദ്ധി', '\u0628\u064F\u062F\u0651\u0650\u06BE'),
        ('കൂട്ടുകാർ', '\u06A9\u064F\u0648\u0652\u068A\u0651\u064F\u06A9\u064E\u0627\u0694\u0652'),
      ];

      for (final (ml, expected) in cases) {
        expect(
          ArabiMalayalamEngine.transliterate(ml),
          expected,
          reason: 'Mismatch for $ml',
        );
      }
    });

    test('smart aspirated consonant keyboard insertion attaches diacritic to base', () {
      const kha = '\u06A9\u06BE'; // کھ
      final r1 = ArabiMalayalamEngine.insertSmartDiacriticAtCursor(
        kha,
        kha.length,
        ArabiMalayalamEngine.fatha,
      );
      expect(r1.text, '\u06A9\u064E\u06BE'); // کَھ

      const dha = '\u062F\u06BE'; // دھ
      final r2 = ArabiMalayalamEngine.insertSmartDiacriticAtCursor(
        dha,
        dha.length,
        ArabiMalayalamEngine.shadda,
      );
      final r3 = ArabiMalayalamEngine.insertSmartDiacriticAtCursor(
        r2.text,
        r2.cursorOffset,
        ArabiMalayalamEngine.kasra,
      );
      expect(r3.text, '\u062F\u0651\u0650\u06BE'); // دِّھ
    });

    test('Whiteboard ArabicHarakatHelper redirects mark from ھ to base', () {
      const word = '\u062F\u064F\u0647\u0652\u06A9\u06BE'; // دُهْکھ
      final clusters = ArabicHarakatHelper.splitIntoClusters(word);
      final heIndex = clusters.length - 1;
      final edited = ArabicHarakatHelper.applyHarakatAtCluster(
        word,
        heIndex,
        ArabicHarakatHelper.fatha,
      );
      expect(edited.text, '\u062F\u064F\u0647\u0652\u06A9\u064E\u06BE');
    });

    test('optional Arabic-Indic digits and loanword Fa toggles', () {
      expect(
        ArabiMalayalamEngine.transliterate(
          'ഫലം 2026',
          options: const ArabiMalayalamOptions(
            useArabicIndicDigits: true,
            useArabicFa: true,
          ),
        ),
        '\u0641\u064E\u0644\u064E\u0645\u0652 \u0662\u0660\u0662\u0666',
      );
    });
  });
}
