export interface TransliterationOptions {
  useArabicIndicDigits?: boolean;
  useArabicFa?: boolean;
}

interface VowelParts {
  diacritic: string;
  extension: string;
}

interface ConsonantDef {
  base: string;
  aspirated: boolean;
}

export const AM_DIACRITICS = {
  FATHA: '\u064E',
  KASRA: '\u0650',
  DAMMA: '\u064F',
  SHORT_E: '\u065A',
  SHORT_O: '\u0657',
  SUKUN: '\u0652',
  SHADDA: '\u0651',
} as const;

export const AM_LETTERS = {
  ALIF: '\u0627',
  ALIF_MADDA: '\u0622',
  YEH: '\u064A',
  WAW: '\u0648',
  DOACHASHMEE_HE: '\u06BE',
  MEEM: '\u0645',
  HEH: '\u0647',
  REH_DOT_BELOW: '\u0694',
  NOON: '\u0646',
  SHEEN_THREE_DOTS: '\u06FA',
} as const;

export const ASPIRATED_BASES = new Set<string>([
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
]);

const INDEPENDENT_VOWELS: Record<string, string> = {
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

const INHERENT_VOWEL: VowelParts = {
  diacritic: '\u064E',
  extension: '',
};

const VIRAMA_VOWEL: VowelParts = {
  diacritic: '\u0652',
  extension: '',
};

const DEPENDENT_VOWELS: Record<string, VowelParts> = {
  '\u0D3E': { diacritic: '\u064E', extension: '\u0627' }, // ാ
  '\u0D3F': { diacritic: '\u0650', extension: '' }, // ി
  '\u0D40': { diacritic: '\u0650', extension: '\u064A\u0652' }, // ീ
  '\u0D41': { diacritic: '\u064F', extension: '' }, // ു
  '\u0D42': { diacritic: '\u064F', extension: '\u0648\u0652' }, // ൂ
  '\u0D43': { diacritic: '\u0652', extension: '\u0694\u0652' }, // ൃ
  '\u0D46': { diacritic: '\u065A', extension: '' }, // െ
  '\u0D47': { diacritic: '\u065A', extension: '\u064A\u0652' }, // േ
  '\u0D48': { diacritic: '\u064E', extension: '\u064A\u0652' }, // ൈ
  '\u0D4A': { diacritic: '\u0657', extension: '' }, // ൊ
  '\u0D4B': { diacritic: '\u0657', extension: '\u0648\u0652' }, // ോ
  '\u0D57': { diacritic: '\u064E', extension: '\u0648\u0652' }, // ൗ
  '\u0D4C': { diacritic: '\u064E', extension: '\u0648\u0652' }, // ൌ
  '\u0D4D': VIRAMA_VOWEL, // ്
};

const CONSONANTS: Record<string, ConsonantDef> = {
  // Ka-varga
  '\u0D15': { base: '\u06A9', aspirated: false }, // ക
  '\u0D16': { base: '\u06A9', aspirated: true }, // ഖ
  '\u0D17': { base: '\u06AF', aspirated: false }, // ഗ
  '\u0D18': { base: '\u06AF', aspirated: true }, // ഘ
  '\u0D19': { base: '\u063A', aspirated: false }, // ങ
  // Cha-varga
  '\u0D1A': { base: '\u0686', aspirated: false }, // ച
  '\u0D1B': { base: '\u0686', aspirated: true }, // ഛ
  '\u0D1C': { base: '\u062C', aspirated: false }, // ജ
  '\u0D1D': { base: '\u062C', aspirated: true }, // ഝ
  '\u0D1E': { base: '\u06BF', aspirated: false }, // ഞ
  // Ta-varga (Retroflex)
  '\u0D1F': { base: '\u068A', aspirated: false }, // ട
  '\u0D20': { base: '\u068A', aspirated: true }, // ഠ
  '\u0D21': { base: '\u0697', aspirated: false }, // ഡ
  '\u0D22': { base: '\u0697', aspirated: true }, // ഢ
  '\u0D23': { base: '\u06B9', aspirated: false }, // ണ
  // Tha-varga (Dental)
  '\u0D24': { base: '\u062A', aspirated: false }, // ത
  '\u0D25': { base: '\u062A', aspirated: true }, // ഥ
  '\u0D26': { base: '\u062F', aspirated: false }, // ദ
  '\u0D27': { base: '\u062F', aspirated: true }, // ധ
  '\u0D28': { base: '\u0646', aspirated: false }, // ന
  // Pa-varga
  '\u0D2A': { base: '\u067E', aspirated: false }, // പ
  '\u0D2B': { base: '\u067E', aspirated: true }, // ഫ
  '\u0D2C': { base: '\u0628', aspirated: false }, // ബ
  '\u0D2D': { base: '\u0628', aspirated: true }, // ഭ
  '\u0D2E': { base: '\u0645', aspirated: false }, // മ
  // Semi-vowels
  '\u0D2F': { base: '\u064A', aspirated: false }, // യ
  '\u0D30': { base: '\u0694', aspirated: false }, // ര
  '\u0D32': { base: '\u0644', aspirated: false }, // ല
  '\u0D35': { base: '\u0648', aspirated: false }, // വ
  // Sibilants & Aspirate
  '\u0D36': { base: '\u0634', aspirated: false }, // ശ
  '\u0D37': { base: '\u06FA', aspirated: false }, // ഷ
  '\u0D38': { base: '\u0633', aspirated: false }, // സ
  '\u0D39': { base: '\u0647', aspirated: false }, // ഹ
  // Dravidian Consonants
  '\u0D33': { base: '\u0636', aspirated: false }, // ള
  '\u0D34': { base: '\u0698', aspirated: false }, // ഴ
  '\u0D31': { base: '\u0631', aspirated: false }, // റ
};

const CHILLUS: Record<string, string> = {
  '\u0D7A': '\u06B9\u0652', // ൺ -> ڹْ
  '\u0D7B': '\u0646\u0652', // ൻ -> نْ
  '\u0D7C': '\u0694\u0652', // ർ -> ڔْ
  '\u0D7D': '\u0644\u0652', // ൽ -> لْ
  '\u0D7E': '\u0636\u0652', // ൾ -> ضْ
  '\u0D7F': '\u06A9\u0652', // ൿ -> کْ
};

const ANUSVARA_VISARGA: Record<string, string> = {
  '\u0D02': '\u0645\u0652', // ം -> مْ
  '\u0D03': '\u0647\u0652', // ഃ -> هْ
};

const ARABIC_INDIC_DIGITS = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

export function emitConsonant(
  base: string,
  aspirated: boolean,
  shadda: boolean,
  vowelObj: VowelParts
): string {
  return (
    base +
    (shadda ? '\u0651' : '') +
    vowelObj.diacritic +
    (aspirated ? '\u06BE' : '') +
    vowelObj.extension
  );
}

function normalizeMalayalamInput(input: string): string {
  return (
    input
      // 1. Legacy chillu sequences (consonant + virama + ZWJ)
      .replace(/\u0D23\u0D4D\u200D/g, '\u0D7A') // ണ+്+ZWJ -> ൺ
      .replace(/\u0D28\u0D4D\u200D/g, '\u0D7B') // ന+്+ZWJ -> ൻ
      .replace(/\u0D30\u0D4D\u200D/g, '\u0D7C') // ര+്+ZWJ -> ർ
      .replace(/\u0D32\u0D4D\u200D/g, '\u0D7D') // ല+്+ZWJ -> ൽ
      .replace(/\u0D33\u0D4D\u200D/g, '\u0D7E') // ള+്+ZWJ -> ൾ
      // Strip remaining ZWJ / ZWNJ
      .replace(/[\u200D\u200C]/g, '')
      // 2. Compose decomposed vowels
      .replace(/\u0D46\u0D3E/g, '\u0D4A') // െ + ാ -> ൊ
      .replace(/\u0D47\u0D3E/g, '\u0D4B') // േ + ാ -> ോ
  );
}

function consumeFollowingVowel(
  chars: string[],
  idxAfterConsonant: number
): { vowel: VowelParts; nextIndex: number } {
  const next = chars[idxAfterConsonant];
  if (next && DEPENDENT_VOWELS[next]) {
    return {
      vowel: DEPENDENT_VOWELS[next],
      nextIndex: idxAfterConsonant + 1,
    };
  }
  return {
    vowel: INHERENT_VOWEL,
    nextIndex: idxAfterConsonant,
  };
}

function getConsonantDef(
  ch: string | undefined,
  options: TransliterationOptions
): ConsonantDef | null {
  if (!ch) return null;
  if (ch === '\u0D2B' && options.useArabicFa) {
    return { base: '\u0641', aspirated: false }; // ف
  }
  return CONSONANTS[ch] ?? null;
}

export function transliterateMalayalamToArabiMalayalam(
  rawInput: string,
  options: TransliterationOptions = {}
): string {
  if (!rawInput) return '';
  const normalized = normalizeMalayalamInput(rawInput);
  const chars = Array.from(normalized);
  let out = '';
  let i = 0;

  while (i < chars.length) {
    const ch = chars[i];
    const next1 = chars[i + 1];
    const next2 = chars[i + 2];

    // 3. Special Conjuncts (Check BEFORE generic consonant rules)
    // റ്റ (റ + ് + റ)
    if (ch === '\u0D31' && next1 === '\u0D4D' && next2 === '\u0D31') {
      const { vowel, nextIndex } = consumeFollowingVowel(chars, i + 3);
      out += emitConsonant('\u0694', false, true, vowel);
      i = nextIndex;
      continue;
    }

    // ന്റ (ന + ് + റ OR ൻ + ് + റ)
    if (
      (ch === '\u0D28' || ch === '\u0D7B') &&
      next1 === '\u0D4D' &&
      next2 === '\u0D31'
    ) {
      const { vowel, nextIndex } = consumeFollowingVowel(chars, i + 3);
      out += '\u0646\u0652' + emitConsonant('\u0694', false, false, vowel);
      i = nextIndex;
      continue;
    }

    // ക്ഷ (ക + ് + ഷ)
    if (ch === '\u0D15' && next1 === '\u0D4D' && next2 === '\u0D37') {
      const { vowel, nextIndex } = consumeFollowingVowel(chars, i + 3);
      out += '\u06A9\u0652' + emitConsonant('\u06FA', false, false, vowel);
      i = nextIndex;
      continue;
    }

    // 4. Gemination / Shadda (ّ) Rule & General Consonant Rule
    const c1 = getConsonantDef(ch, options);
    if (c1) {
      if (next1 === '\u0D4D' && next2) {
        const c2 = getConsonantDef(next2, options);
        if (c2 && !c1.aspirated && c1.base === c2.base) {
          const { vowel, nextIndex } = consumeFollowingVowel(chars, i + 3);
          out += emitConsonant(c2.base, c2.aspirated, true, vowel);
          i = nextIndex;
          continue;
        }
      }

      // 5. General Consonant Rule
      const { vowel, nextIndex } = consumeFollowingVowel(chars, i + 1);
      out += emitConsonant(c1.base, c1.aspirated, false, vowel);
      i = nextIndex;
      continue;
    }

    // 6. Independent Vowels, Chillus, Anusvara, Visarga
    if (INDEPENDENT_VOWELS[ch]) {
      out += INDEPENDENT_VOWELS[ch];
      i++;
      continue;
    }
    if (ANUSVARA_VISARGA[ch]) {
      out += ANUSVARA_VISARGA[ch];
      i++;
      continue;
    }
    if (CHILLUS[ch]) {
      out += CHILLUS[ch];
      i++;
      continue;
    }

    // Punctuation & Digits
    if (ch === ',') {
      out += '\u060C';
      i++;
      continue;
    }
    if (ch === '?') {
      out += '\u061F';
      i++;
      continue;
    }

    const code = ch.codePointAt(0) ?? 0;
    // ASCII digits 0-9
    if (code >= 0x30 && code <= 0x39) {
      const d = code - 0x30;
      out += options.useArabicIndicDigits ? ARABIC_INDIC_DIGITS[d] : String(d);
      i++;
      continue;
    }
    // Malayalam digits ൦-൯
    if (code >= 0x0d66 && code <= 0x0d6f) {
      const d = code - 0x0d66;
      out += options.useArabicIndicDigits ? ARABIC_INDIC_DIGITS[d] : String(d);
      i++;
      continue;
    }

    // Preserve spaces, newlines, and other characters
    out += ch;
    i++;
  }

  return out;
}

// ============================================================================
// ARABI-MALAYALAM KEYBOARD LAYOUT & SMART DIACRITIC INSERTION
// ============================================================================

export interface KeyboardKeyDef {
  label: string;
  value: string;
  isDiacritic?: boolean;
}

export const LAYER1_DIACRITIC_BAR: KeyboardKeyDef[] = [
  { label: 'ـَ', value: '\u064E', isDiacritic: true },
  { label: 'ـِ', value: '\u0650', isDiacritic: true },
  { label: 'ـُ', value: '\u064F', isDiacritic: true },
  { label: 'ـٚ', value: '\u065A', isDiacritic: true },
  { label: 'ـٗ', value: '\u0657', isDiacritic: true },
  { label: 'ـْ', value: '\u0652', isDiacritic: true },
  { label: 'ـّ', value: '\u0651', isDiacritic: true },
  { label: 'ا', value: 'ا' },
  { label: 'آ', value: 'آ' },
  { label: 'ي', value: 'ي' },
  { label: 'و', value: 'و' },
  { label: 'ء', value: 'ء' },
];

export const LAYER1_CONSONANT_ROWS: string[][] = [
  // Row 1 (ക വർഗ്ഗം)
  ['ک', 'کھ', 'گ', 'گھ', 'غ'],
  // Row 2 (ച വർഗ്ഗം — includes چھ)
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

export const LAYER2_ARABIC_LETTERS: string[] = [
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

export const LAYER2_TANWEEN_AND_MARKS: KeyboardKeyDef[] = [
  { label: 'ـً', value: '\u064B', isDiacritic: true },
  { label: 'ـٍ', value: '\u064D', isDiacritic: true },
  { label: 'ـٌ', value: '\u064C', isDiacritic: true },
  { label: 'ـٰ', value: '\u0670', isDiacritic: true },
  { label: 'ـٓ', value: '\u0653', isDiacritic: true },
];

export const LAYER2_NUMERALS: string[] = [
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

function isCombiningArabicMarkCode(code: number): boolean {
  return (
    (code >= 0x0610 && code <= 0x061a) ||
    (code >= 0x064b && code <= 0x065f) ||
    code === 0x0670 ||
    (code >= 0x06d6 && code <= 0x06ed) ||
    (code >= 0x08d3 && code <= 0x08ff)
  );
}

function isArabicBaseCode(code: number): boolean {
  return (
    (code >= 0x0620 && code <= 0x064a) ||
    (code >= 0x066e && code <= 0x06d5 && code !== 0x0670) ||
    (code >= 0x06ee && code <= 0x06ff) ||
    (code >= 0x0750 && code <= 0x077f) ||
    (code >= 0x08a0 && code <= 0x08cf)
  );
}

function mergeDiacriticIntoMarks(existingMarks: string, mark: string): string {
  const existing = Array.from(existingMarks);
  const shadda = '\u0651';
  const hasShadda = existing.includes(shadda);
  const nonShadda = existing.filter((m) => m !== shadda);

  if (mark === shadda) {
    // Toggle Shadda while preserving any existing vowel mark (keeping Shadda first)
    return (hasShadda ? '' : shadda) + nonShadda.join('');
  }

  // If tapping the exact same vowel diacritic again, toggle it off cleanly
  if (nonShadda.length === 1 && nonShadda[0] === mark) {
    return hasShadda ? shadda : '';
  }

  // Keep Shadda first, followed by the new vowel diacritic
  return (hasShadda ? shadda : '') + mark;
}

/**
 * Smart Diacritic Insertion:
 * If the character immediately before [cursorPos] is `ھ` (\u06BE) preceded by an
 * aspirated base letter (ک, گ, چ, ج, ڊ, ڗ, ت, د, پ, ب) and its existing marks,
 * inserts/updates the diacritic BEFORE `ھ` onto the base consonant, keeping
 * Shadda (`ّ`) before vowel diacritics.
 */
export function insertSmartDiacriticAtCursor(
  text: string,
  cursorPos: number,
  mark: string
): { text: string; cursorPos: number } {
  const safeCursor = Math.max(0, Math.min(cursorPos, text.length));
  const before = text.slice(0, safeCursor);
  const after = text.slice(safeCursor);

  if (before.length === 0) {
    return { text: mark + after, cursorPos: mark.length };
  }

  // 1. Check if character immediately before cursor is `ھ` (\u06BE)
  if (before.endsWith('\u06BE')) {
    const beforeHe = before.slice(0, -1);
    let idx = beforeHe.length;
    while (idx > 0 && isCombiningArabicMarkCode(beforeHe.charCodeAt(idx - 1))) {
      idx--;
    }
    if (idx > 0) {
      const baseChar = beforeHe.slice(idx - 1, idx);
      if (ASPIRATED_BASES.has(baseChar)) {
        const existingMarks = beforeHe.slice(idx);
        const nextMarks = mergeDiacriticIntoMarks(existingMarks, mark);
        const updatedBefore =
          beforeHe.slice(0, idx) + nextMarks + '\u06BE';
        return {
          text: updatedBefore + after,
          cursorPos: updatedBefore.length,
        };
      }
    }
  }

  // 2. Otherwise check if character before cursor belongs to an Arabic base letter cluster
  let idx = before.length;
  while (idx > 0 && isCombiningArabicMarkCode(before.charCodeAt(idx - 1))) {
    idx--;
  }
  if (idx > 0) {
    const baseChar = before.slice(idx - 1, idx);
    const code = baseChar.codePointAt(0) ?? 0;
    if (isArabicBaseCode(code) && baseChar !== '\u06BE') {
      const existingMarks = before.slice(idx);
      const nextMarks = mergeDiacriticIntoMarks(existingMarks, mark);
      const updatedBefore = before.slice(0, idx) + nextMarks;
      return {
        text: updatedBefore + after,
        cursorPos: updatedBefore.length,
      };
    }
  }

  // Fallback: insert directly at cursor
  return {
    text: before + mark + after,
    cursorPos: before.length + mark.length,
  };
}

export function insertTextAtCursor(
  text: string,
  cursorPos: number,
  insertion: string
): { text: string; cursorPos: number } {
  const safeCursor = Math.max(0, Math.min(cursorPos, text.length));
  const before = text.slice(0, safeCursor);
  const after = text.slice(safeCursor);
  const next = before + insertion + after;
  return {
    text: next,
    cursorPos: before.length + insertion.length,
  };
}

export function backspaceAtCursor(
  text: string,
  cursorPos: number
): { text: string; cursorPos: number } {
  const safeCursor = Math.max(0, Math.min(cursorPos, text.length));
  if (safeCursor === 0) return { text, cursorPos: 0 };
  const before = text.slice(0, safeCursor);
  const after = text.slice(safeCursor);
  const chars = Array.from(before);
  chars.pop();
  const nextBefore = chars.join('');
  return {
    text: nextBefore + after,
    cursorPos: nextBefore.length,
  };
}

export const MANDATORY_TRANSLITERATION_TESTS: Array<{
  malayalam: string;
  expected: string;
}> = [
  { malayalam: 'മലയാളം', expected: 'مَلَيَاضَمْ' },
  { malayalam: 'അറബിമലയാളം', expected: 'اَرَبِمَلَيَاضَمْ' },
  { malayalam: 'അമ്മ', expected: '\u0627\u064E\u0645\u0651\u064E' }, // اَمَّ
  { malayalam: 'പള്ളി', expected: '\u067E\u064E\u0636\u0651\u0650' }, // پَضِّ
  { malayalam: 'കേരളം', expected: 'کٚيْڔَضَمْ' },
  { malayalam: 'എന്റെ', expected: 'اٚنْڔٚ' },
  { malayalam: 'അക്ഷരം', expected: 'اَکْۺَڔَمْ' },
  { malayalam: 'വീട്', expected: 'وِيْڊْ' },
  { malayalam: 'ദുഃഖം', expected: 'دُهْکَھمْ' },
  { malayalam: 'ഭക്തി', expected: 'بَھکْتِ' },
  { malayalam: 'ഫലം', expected: 'پَھلَمْ' },
  { malayalam: 'ഖാദിം', expected: 'کَھادِمْ' },
  { malayalam: 'ബുദ്ധി', expected: '\u0628\u064F\u062F\u0651\u0650\u06BE' }, // بُدِّھ
  { malayalam: 'കൂട്ടുകാർ', expected: '\u06A9\u064F\u0648\u0652\u068A\u0651\u064F\u06A9\u064E\u0627\u0694\u0652' }, // کُوْڊُّکَاڔْ
];
