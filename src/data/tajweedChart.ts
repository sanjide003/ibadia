export interface TajweedRuleChartRow {
  index: number;
  ruleAr: string;
  ruleArabiMl: string;
  ruleMl: string;
  ruleEn: string;
  letters: string;
  lettersNoteArabiMl?: string;
  lettersNoteMl?: string;
  examples: string[];
}

export interface TajweedRuleChartTable {
  id: string;
  titleAr: string;
  titleArabiMl: string;
  titleMl: string;
  titleEn: string;
  rows: TajweedRuleChartRow[];
}

export interface WaqfChartRow {
  sign: string;
  nameAr: string;
  meaningArabiMl: string;
  meaningMl: string;
  meaningEn: string;
}

export const TAJWEED_CHART_COLUMNS = {
  ruleArabiMl: 'وِدَھَغَّضْ',
  lettersArabiMl: 'اَکْشَرَغَّضْ',
  examplesArabiMl: 'اُدَاھَرَنَمْ',
  waqfTitleAr: 'عَلَامَاتُ الْوَقْفِ',
  waqfTitleArabiMl: 'وَقْفِنْڔ\u065A اَڊَیَاضَغَّضُمْ وِیَاکْھِیَانَغَّضُمْ',
  waqfTitleMl: 'വഖ്ഫിന്റെ അടയാളങ്ങളും വ്യാഖ്യാനങ്ങളും',
  waqfTitleEn: 'Waqf (Pause) Signs & Meanings',
  waqfSignArabiMl: 'اَڊَیَاضَمْ',
  waqfMeaningArabiMl: 'وِیَاکْھِیَانَمْ',
} as const;

export const TAJWEED_RULE_CHART_TABLES: TajweedRuleChartTable[] = [
  {
    id: 'noon_sakinah',
    titleAr: 'أَحْكَامُ النُّونِ السَّاكِنَةِ وَالتَّنْوِينِ',
    titleArabiMl: 'سَاکِنَایَ نُونِنْڔ\u065Aیُمْ تَنْوِينِنْڔ\u065Aیُمْ نِیَمَغَّضْ',
    titleMl: 'സാക്കിനായ നൂനിന്റേയും തൻവീനിന്റേയും നിയമങ്ങൾ',
    titleEn: 'Rules of Noon Sakinah & Tanween',
    rows: [
      {
        index: 1,
        ruleAr: 'إِظْهَارٌ',
        ruleArabiMl: '(وِضُووَاکِّ اُچَّڔِکَّلْ)',
        ruleMl: 'വ്യക്തമാക്കി ഉച്ചരിക്കൽ',
        ruleEn: 'Clear pronunciation without nasalization',
        letters: 'ء  ه  ع  ح  غ  خ',
        examples: ['مَنْ آمَنَ', 'سَمِيعٌ عَلِيمٌ'],
      },
      {
        index: 2,
        ruleAr: 'إِدْغَامٌ بِغُنَّةٍ',
        ruleArabiMl: '(شَدُّوڊُ کُوڊِ مَنِّکَّلْ)',
        ruleMl: 'ശദ്ദോടുകൂടി മണിക്കൽ',
        ruleEn: 'Merging with nasalization (Ghunnah)',
        letters: 'ن  و  م  ي',
        examples: ['عَنْ مَّنْ', 'خَيْرًا يَرَهُ'],
      },
      {
        index: 3,
        ruleAr: 'إِدْغَامٌ بِلَا غُنَّةٍ',
        ruleArabiMl: '(مَنِّکَّلْ کُوڊَات\u065A شَدُّ چ\u065Aيَّلْ)',
        ruleMl: 'മണിക്കൽ കൂടാതെ ശദ്ദ് ചെയ്യൽ',
        ruleEn: 'Merging without nasalization',
        letters: 'ل  ر',
        examples: ['مِنْ رَّبِّهِمْ', 'مَالًا لُّبَدًا'],
      },
      {
        index: 4,
        ruleAr: 'إِقْلَابٌ',
        ruleArabiMl: '(مِیمَاکِّ مَرَچُّ مَنِّکَّلْ)',
        ruleMl: 'മീമാക്കി മറച്ചു മണിക്കൽ',
        ruleEn: 'Converting to Meem with nasalization',
        letters: 'ب',
        examples: ['أَنْ ۢ بُورِكَ', 'سَمِيعٌ ۢ بَصِيرٌ'],
      },
      {
        index: 5,
        ruleAr: 'إِخْفَاءٌ',
        ruleArabiMl: '(تَرِمُوکِلَیکُّ مَرَچُّ مَنِّکَّلْ)',
        ruleMl: 'തരിമൂക്കിലേക്ക് മറച്ചു മണിക്കൽ',
        ruleEn: 'Hiding the sound with soft nasalization',
        letters: 'ت  ث  ج  د  ذ  ز  س  ش  ص  ض  ط  ظ  ف  ق  ك',
        examples: ['مَنْ ذَا الَّذِي', 'عَدْنٍ تَجْرِي'],
      },
    ],
  },
  {
    id: 'meem_sakinah',
    titleAr: 'أَحْكَامُ الْمِيمِ السَّاكِنَةِ',
    titleArabiMl: 'سَاکِنَایَ مِیمِنْڔ\u065A نِیَمَغَّضْ',
    titleMl: 'സാക്കിനായ മീമിന്റെ നിയമങ്ങൾ',
    titleEn: 'Rules of Meem Sakinah',
    rows: [
      {
        index: 1,
        ruleAr: 'إِدْغَامٌ',
        ruleArabiMl: '(لَیِپِّکَّلْ)',
        ruleMl: 'ലയിപ്പിക്കൽ',
        ruleEn: 'Merging Meem into Meem with Ghunnah',
        letters: 'م',
        examples: ['قَبْلَهُمْ مِّنْ قَرْيَةٍ'],
      },
      {
        index: 2,
        ruleAr: 'إِخْفَاءٌ',
        ruleArabiMl: '(مَرَکَّلْ)',
        ruleMl: 'മറക്കൽ',
        ruleEn: 'Labial concealment before Baa',
        letters: 'ب',
        examples: ['تَأْتِيهِمْ بَغْتَةً'],
      },
      {
        index: 3,
        ruleAr: 'إِظْهَارٌ',
        ruleArabiMl: '(وِضُووَاکَّلْ)',
        ruleMl: 'വ്യക്തമാക്കൽ',
        ruleEn: 'Clear pronunciation before remaining 26 letters',
        letters: 'ا ت ث ج ح خ د ذ ر ز س ش ص ض ط ظ ع غ ف ق ك ل ن و ه ي',
        lettersNoteArabiMl: '(م، ب اَضَّات\u065A ٢٦ اَکْشَرَغَّضْ)',
        lettersNoteMl: 'മീം, ബാഅ് അല്ലാത്ത 26 അക്ഷരങ്ങൾ',
        examples: [
          'أَنْعَمْتَ عَلَيْهِمْ غَيْرِ الْمَغْضُوبِ عَلَيْهِمْ وَلَا الضَّالِّينَ',
        ],
      },
    ],
  },
];

export const WAQF_CHART_ROWS: WaqfChartRow[] = [
  {
    sign: '۝',
    nameAr: 'رَأْسُ آيَةٍ',
    meaningArabiMl: 'آیَتْ اَوَسَانِچَّکُڹُّ',
    meaningMl: 'ആയത്ത് അവസാനിക്കുന്നു',
    meaningEn: 'End of Ayah',
  },
  {
    sign: 'قلى',
    nameAr: 'اَلْوَقْفُ أَوْلَى',
    meaningArabiMl: 'وَقْفْ چ\u065Aيَّلَانُ ا\u065Aيرَوُمْ نَلَّتُ',
    meaningMl: 'വഖ്ഫ് ചെയ്യലാണ് ഏറ്റവും നല്ലത്',
    meaningEn: 'Stopping is preferable',
  },
  {
    sign: 'ط',
    nameAr: 'وَقْفٌ مُطْلَقٌ',
    meaningArabiMl: 'وَقْفْ چ\u065Aيَّلَانُ نَلَّتُ',
    meaningMl: 'വഖ്ഫ് ചെയ്യലാണ് നല്ലത്',
    meaningEn: 'Absolute pause — good to stop',
  },
  {
    sign: 'م',
    nameAr: 'وَقْفٌ لَازِمٌ',
    meaningArabiMl: 'وَقْفْ نِرْبَنْدَھَمْ',
    meaningMl: 'വഖ്ഫ് നിർബന്ധം',
    meaningEn: 'Compulsory stop',
  },
  {
    sign: 'ج',
    nameAr: 'وَقْفٌ جَائِزٌ',
    meaningArabiMl: 'وَقْفْ چ\u065Aيَّلُمْ چ\u065Aيَّاتِڔِکَّلُمْ سَمَمْ',
    meaningMl: 'വഖ്ഫ് ചെയ്യലും ചെയ്യാതിരിക്കലും സമം',
    meaningEn: 'Permissible — equal to stop or continue',
  },
  {
    sign: 'صلى',
    nameAr: 'اَلْوَصْلُ أَوْلَى',
    meaningArabiMl: 'چ\u065Aيرْتُّ ا\u065Bوتَلَانُ ا\u065Aيرَوُمْ نَلَّتُ',
    meaningMl: 'ചേർത്ത് ഓതലാണ് ഏറ്റവും നല്ലത്',
    meaningEn: 'Continuing without stopping is preferable',
  },
  {
    sign: 'ز',
    nameAr: 'وَقْفٌ مُجَوَّزٌ',
    meaningArabiMl: 'چ\u065Aيرْتُّ ا\u065Bوتَلَانُ نَلَّتُ',
    meaningMl: 'ചേർത്ത് ഓതലാണ് നല്ലത്',
    meaningEn: 'Continuing is better',
  },
  {
    sign: 'ق',
    nameAr: 'قِيلَ عَلَيْهِ الْوَقْفُ',
    meaningArabiMl: 'نِرْتَّام\u065Aنُّ اَبِپْرَایَمُڹْڊُ',
    meaningMl: 'നിർത്താമെന്ന് അഭിപ്രായമുണ്ട്',
    meaningEn: 'Some scholars permit stopping here',
  },
  {
    sign: '∴ ∴',
    nameAr: 'وَقْفُ مُعَانَقَةٌ / وَقْفُ مُرَاقَبَةٌ',
    meaningArabiMl: 'نِرْتُنَّ پَکْشَمْ رَڹْڊِلْ ا\u065Bرِڊَتُّ نِرْتَّاوُو',
    meaningMl: 'നിർത്തുന്ന പക്ഷം രണ്ടിൽ ഒരിടത്ത് നിർത്താവൂ',
    meaningEn: 'Stop at either one of the two marks, not both',
  },
  {
    sign: 'لا',
    nameAr: 'لَا تَقِفْ',
    meaningArabiMl: 'نِرْتَّڔُتُ',
    meaningMl: 'നിർത്തരുത്',
    meaningEn: 'Do not stop',
  },
];
