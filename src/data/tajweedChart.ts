export interface TajweedRuleChartRow {
  index: number;
  ruleAr: string;
  ruleMl: string;
  letters: string;
  lettersNoteMl?: string;
  examples: string[];
}

export interface TajweedRuleChartTable {
  id: 'noon_sakinah' | 'meem_sakinah';
  titleAr: string;
  titleMl: string;
  rows: TajweedRuleChartRow[];
}

export interface WaqfChartRow {
  sign: string;
  nameAr: string;
  meaningMl: string;
}

export const TAJWEED_CHART_COLUMNS = {
  ruleAr: 'الْحُكْمُ',
  ruleMl: 'നിയമം',
  lettersAr: 'الْحُرُوفُ',
  lettersMl: 'അക്ഷരങ്ങൾ',
  examplesAr: 'الْأَمْثِلَةُ',
  examplesMl: 'ഉദാഹരണങ്ങൾ',
  waqfTitleAr: 'عَلَامَاتُ الْوَقْفِ',
  waqfTitleMl: 'വഖ്ഫിന്റെ അടയാളങ്ങളും നിയമങ്ങളും',
  waqfSignAr: 'الْعَلَامَةُ',
  waqfSignMl: 'ചിഹ്നം',
  waqfNameAr: 'الِاسْمُ',
  waqfNameMl: 'പേര്',
  waqfMeaningAr: 'الْمَعْنَى وَالْحُكْمُ',
  waqfMeaningMl: 'നിയമവും അർത്ഥവും',
} as const;

export const TAJWEED_RULE_CHART_TABLES: TajweedRuleChartTable[] = [
  {
    id: 'noon_sakinah',
    titleAr: 'أَحْكَامُ النُّونِ السَّاكِنَةِ وَالتَّنْوِينِ',
    titleMl: 'സാക്കിനായ നൂനിന്റേയും തൻവീനിന്റേയും നിയമങ്ങൾ',
    rows: [
      {
        index: 1,
        ruleAr: 'إِظْهَارٌ',
        ruleMl: 'വ്യക്തമാക്കി ഉച്ചരിക്കൽ',
        letters: 'ء  هـ  ع  ح  غ  خ',
        examples: ['مَنْ آمَنَ', 'سَمِيعٌ عَلِيمٌ'],
      },
      {
        index: 2,
        ruleAr: 'إِدْغَامٌ بِغُنَّةٍ',
        ruleMl: 'ശദ്ദോടുകൂടി മണിക്കൽ',
        letters: 'ن  و  م  ي',
        examples: ['عَنْ مَّنْ', 'خَيْرًا يَرَهُ'],
      },
      {
        index: 3,
        ruleAr: 'إِدْغَامٌ بِلَا غُنَّةٍ',
        ruleMl: 'മണിക്കൽ കൂടാതെ ശദ്ദ് ചെയ്യൽ',
        letters: 'ل  ر',
        examples: ['مِنْ رَّبِّهِمْ', 'مَالًا لُّبَدًا'],
      },
      {
        index: 4,
        ruleAr: 'إِقْلَابٌ',
        ruleMl: 'മീമാക്കി മറച്ചു മണിക്കൽ',
        letters: 'ب',
        examples: ['أَنْ ۢ بُورِكَ', 'سَمِيعٌ ۢ بَصِيرٌ'],
      },
      {
        index: 5,
        ruleAr: 'إِخْفَاءٌ',
        ruleMl: 'തരിമൂക്കിലേക്ക് മറച്ചു മണിക്കൽ',
        letters: 'ت  ث  ج  د  ذ  ز  س  ش  ص  ض  ط  ظ  ف  ق  ك',
        examples: ['مَنْ ذَا الَّذِي', 'عَدْنٍ تَجْرِي'],
      },
    ],
  },
  {
    id: 'meem_sakinah',
    titleAr: 'أَحْكَامُ الْمِيمِ السَّاكِنَةِ',
    titleMl: 'സാക്കിനായ മീമിന്റെ നിയമങ്ങൾ',
    rows: [
      {
        index: 1,
        ruleAr: 'إِدْغَامٌ',
        ruleMl: 'ലയിപ്പിച്ച് മണിക്കൽ',
        letters: 'م',
        examples: ['قَبْلَهُمْ مِّنْ قَرْيَةٍ'],
      },
      {
        index: 2,
        ruleAr: 'إِخْفَاءٌ',
        ruleMl: 'ചുണ്ടുകൾ മറച്ചു മണിക്കൽ',
        letters: 'ب',
        examples: ['تَأْتِيهِمْ بَغْتَةً'],
      },
      {
        index: 3,
        ruleAr: 'إِظْهَارٌ',
        ruleMl: 'വ്യക്തമാക്കി ഉച്ചരിക്കൽ',
        letters: 'ا ت ث ج ح خ د ذ ر ز س ش ص ض ط ظ ع غ ف ق ك ل ن و هـ ي',
        lettersNoteMl: 'മീം (م), ബാഅ് (ب) അല്ലാത്ത 26 അക്ഷരങ്ങൾ',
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
    meaningMl: 'ആയത്ത് അവസാനിക്കുന്നു (നിർത്തുക)',
  },
  {
    sign: 'قلى',
    nameAr: 'اَلْوَقْفُ أَوْلَى',
    meaningMl: 'വഖ്ഫ് ചെയ്യലാണ് (നിർത്തലാണ്) ഏറ്റവും നല്ലത്',
  },
  {
    sign: 'ط',
    nameAr: 'وَقْفٌ مُطْلَقٌ',
    meaningMl: 'വഖ്ഫ് ചെയ്യലാണ് നല്ലത്',
  },
  {
    sign: 'م',
    nameAr: 'وَقْفٌ لَازِمٌ',
    meaningMl: 'വഖ്ഫ് ചെയ്യൽ (നിർത്തൽ) നിർബന്ധം',
  },
  {
    sign: 'ج',
    nameAr: 'وَقْفٌ جَائِزٌ',
    meaningMl: 'വഖ്ഫ് ചെയ്യലും ചേർത്ത് ഓതലും സമം',
  },
  {
    sign: 'صلى',
    nameAr: 'اَلْوَصْلُ أَوْلَى',
    meaningMl: 'ചേർത്ത് ഓതലാണ് ഏറ്റവും നല്ലത്',
  },
  {
    sign: 'ز',
    nameAr: 'وَقْفٌ مُجَوَّزٌ',
    meaningMl: 'ചേർത്ത് ഓതലാണ് നല്ലത്',
  },
  {
    sign: 'ق',
    nameAr: 'قِيلَ عَلَيْهِ الْوَقْفُ',
    meaningMl: 'നിർത്താമെന്ന് അഭിപ്രായമുണ്ട് (ചേർത്തോതുന്നതാണ് ഉത്തമം)',
  },
  {
    sign: '∴ ∴',
    nameAr: 'وَقْفُ مُعَانَقَةٌ / مُرَاقَبَةٌ',
    meaningMl: 'നിർത്തുന്ന പക്ഷം രണ്ടിൽ ഒരിടത്ത് മാത്രം നിർത്താവൂ',
  },
  {
    sign: 'لا',
    nameAr: 'لَا تَقِفْ',
    meaningMl: 'നിർത്തരുത് (ചേർത്ത് ഓതുക)',
  },
];
