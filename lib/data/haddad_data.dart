import 'majlisunnoor_data.dart';

class HaddadSectionMeta {
  final String id;
  final String jumpLabelArabic;

  const HaddadSectionMeta({
    required this.id,
    required this.jumpLabelArabic,
  });
}

class HaddadQuranPassage {
  final String id;
  final String? leadDedication;
  final String? leadHighlightWord;
  final String? basmalah;
  final String arabicText;
  final List<MajlisAyah> ayahs;

  const HaddadQuranPassage({
    required this.id,
    this.leadDedication,
    this.leadHighlightWord,
    this.basmalah,
    required this.arabicText,
    required this.ayahs,
  });

  String toPlainText() {
    final buf = StringBuffer();
    if (leadDedication != null && leadDedication!.isNotEmpty) {
      buf.write(leadDedication);
      if (leadHighlightWord != null && leadHighlightWord!.isNotEmpty) {
        buf.write(' $leadHighlightWord');
      }
      buf.writeln();
    }
    if (basmalah != null && basmalah!.isNotEmpty) {
      buf.writeln(basmalah);
    }
    if (ayahs.isNotEmpty) {
      buf.write(
        ayahs
            .map(
              (a) => '${a.text} ﴿${HaddadCatalog.toArabicDigits(a.number)}﴾',
            )
            .join(' '),
      );
    } else {
      buf.write(arabicText);
    }
    return buf.toString();
  }
}

class HaddadDhikrItem {
  final String id;
  final int indexNumber;
  final String arabicText;
  final int repeatCount;

  const HaddadDhikrItem({
    required this.id,
    required this.indexNumber,
    required this.arabicText,
    required this.repeatCount,
  });

  String toPlainText() =>
      '$arabicText (${HaddadCatalog.toArabicDigits(repeatCount)})';
}

class HaddadDedicationItem {
  final String id;
  final int indexNumber;
  final String text;
  final String promptArabic;

  const HaddadDedicationItem({
    required this.id,
    required this.indexNumber,
    required this.text,
    this.promptArabic = 'الفاتحة',
  });

  String toPlainText() => '$text ($promptArabic)';
}

class HaddadBaithItem {
  final String id;
  final int indexNumber;
  final String right;
  final String left;
  final int repeatCount;

  const HaddadBaithItem({
    required this.id,
    required this.indexNumber,
    required this.right,
    required this.left,
    this.repeatCount = 3,
  });

  String toPlainText() =>
      '$right   —   $left (${HaddadCatalog.toArabicDigits(repeatCount)})';
}

class HaddadCatalog {
  HaddadCatalog._();

  static const String bookletTitleArabic = 'رَاتِبُ الْحَدَّادْ';
  static const String bookletSubtitleArabic = 'رَضِيَ اللَّهُ عَنْهُ';
  static const String basmalah = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';

  static String toArabicDigits(int value) =>
      MajlisunnoorCatalog.toArabicDigits(value);

  static const List<HaddadSectionMeta> sections = [
    HaddadSectionMeta(
      id: 'sec_haddad_quran',
      jumpLabelArabic: 'الفاتحة والقرآن',
    ),
    HaddadSectionMeta(
      id: 'sec_haddad_dhikrs',
      jumpLabelArabic: 'الأذكار (١٨)',
    ),
    HaddadSectionMeta(
      id: 'sec_haddad_muawwidhat',
      jumpLabelArabic: 'الإخلاص والمعوذات',
    ),
    HaddadSectionMeta(
      id: 'sec_haddad_dedications',
      jumpLabelArabic: 'الفواتح',
    ),
    HaddadSectionMeta(
      id: 'sec_haddad_closing',
      jumpLabelArabic: 'الدعاء والأبيات',
    ),
  ];

  // Page 1–2: Opening Dedication + Al-Fatiha + Al-Baqarah (1-5, 163, 255, 284-286)
  static const List<HaddadQuranPassage> openingQuranPassages = [
    HaddadQuranPassage(
      id: 'hq_fatiha',
      leadDedication: 'إِلَى حَضْرَةِ النَّبِيِّ الْمُصْطَفَى مُحَمَّدٍ ﷺ',
      leadHighlightWord: 'الْفَاتِحَة',
      arabicText:
          'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ ۝ الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝ الرَّحْمَٰنِ الرَّحِيمِ ۝ مَالِكِ يَوْمِ الدِّينِ ۝ إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ ۝ اهْدِنَا الصِّرَاطَ الْمُسْتَقِيمَ ۝ صِرَاطَ الَّذِينَ أَنْعَمْتَ عَلَيْهِمْ غَيْرِ الْمَغْضُوبِ عَلَيْهِمْ وَلَا الضَّالِّينَ ۝',
      ayahs: [
        MajlisAyah(number: 1, text: 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ'),
        MajlisAyah(number: 2, text: 'الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ'),
        MajlisAyah(number: 3, text: 'الرَّحْمَٰنِ الرَّحِيمِ'),
        MajlisAyah(number: 4, text: 'مَالِكِ يَوْمِ الدِّينِ'),
        MajlisAyah(number: 5, text: 'إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ'),
        MajlisAyah(number: 6, text: 'اهْدِنَا الصِّرَاطَ الْمُسْتَقِيمَ'),
        MajlisAyah(
          number: 7,
          text:
              'صِرَاطَ الَّذِينَ أَنْعَمْتَ عَلَيْهِمْ غَيْرِ الْمَغْضُوبِ عَلَيْهِمْ وَلَا الضَّالِّينَ',
        ),
      ],
    ),
    HaddadQuranPassage(
      id: 'hq_baqarah_1_5',
      basmalah: basmalah,
      arabicText:
          'الم ۝ ذَٰلِكَ الْكِتَابُ لَا رَيْبَ فِيهِ هُدًى لِّلْمُتَّقِينَ ۝ الَّذِينَ يُؤْمِنُونَ بِالْغَيْبِ وَيُقِيمُونَ الصَّلَاةَ وَمِمَّا رَزَقْنَاهُمْ يُنفِقُونَ ۝ وَالَّذِينَ يُؤْمِنُونَ بِمَا أُنزِلَ إِلَيْكَ وَمَا أُنزِلَ مِن قَبْلِكَ وَبِالْآخِرَةِ هُمْ يُوقِنُونَ ۝ أُولَٰئِكَ عَلَىٰ هُدًى مِّن رَّبِّهِمْ وَأُولَٰئِكَ هُمُ الْمُفْلِحُونَ ۝',
      ayahs: [
        MajlisAyah(number: 1, text: 'الم'),
        MajlisAyah(
          number: 2,
          text: 'ذَٰلِكَ الْكِتَابُ لَا رَيْبَ فِيهِ هُدًى لِّلْمُتَّقِينَ',
        ),
        MajlisAyah(
          number: 3,
          text:
              'الَّذِينَ يُؤْمِنُونَ بِالْغَيْبِ وَيُقِيمُونَ الصَّلَاةَ وَمِمَّا رَزَقْنَاهُمْ يُنفِقُونَ',
        ),
        MajlisAyah(
          number: 4,
          text:
              'وَالَّذِينَ يُؤْمِنُونَ بِمَا أُنزِلَ إِلَيْكَ وَمَا أُنزِلَ مِن قَبْلِكَ وَبِالْآخِرَةِ هُمْ يُوقِنُونَ',
        ),
        MajlisAyah(
          number: 5,
          text:
              'أُولَٰئِكَ عَلَىٰ هُدًى مِّن رَّبِّهِمْ وَأُولَٰئِكَ هُمُ الْمُفْلِحُونَ',
        ),
      ],
    ),
    HaddadQuranPassage(
      id: 'hq_baqarah_163',
      arabicText:
          'وَإِلَٰهُكُمْ إِلَٰهٌ وَاحِدٌ لَّا إِلَٰهَ إِلَّا هُوَ الرَّحْمَٰنُ الرَّحِيمُ ۝',
      ayahs: [
        MajlisAyah(
          number: 163,
          text:
              'وَإِلَٰهُكُمْ إِلَٰهٌ وَاحِدٌ لَّا إِلَٰهَ إِلَّا هُوَ الرَّحْمَٰنُ الرَّحِيمُ',
        ),
      ],
    ),
    HaddadQuranPassage(
      id: 'hq_ayatul_kursi',
      arabicText:
          'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ لَّهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ مَن ذَا الَّذِي يَشْفَعُ عِندَهُ إِلَّا بِإِذْنِهِ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا خَلْفَهُمْ وَلَا يُحِيطُونَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ وَلَا يَئُودُهُ حِفْظُهُمَا وَهُوَ الْعَلِيُّ الْعَظِيمُ ۝',
      ayahs: [
        MajlisAyah(
          number: 255,
          text:
              'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ لَّهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ مَن ذَا الَّذِي يَشْفَعُ عِندَهُ إِلَّا بِإِذْنِهِ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا خَلْفَهُمْ وَلَا يُحِيطُونَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ وَلَا يَئُودُهُ حِفْظُهُمَا وَهُوَ الْعَلِيُّ الْعَظِيمُ',
        ),
      ],
    ),
    HaddadQuranPassage(
      id: 'hq_baqarah_284',
      arabicText:
          'لِلَّهِ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ وَإِن تُبْدُوا مَا فِي أَنفُسِكُمْ أَوْ تُخْفُوهُ يُحَاسِبْكُم بِهِ اللَّهُ فَيَغْفِرُ لِمَن يَشَاءُ وَيُعَذِّبُ مَن يَشَاءُ وَاللَّهُ عَلَىٰ كُلِّ شَيْءٍ قَدِيرٌ ۝',
      ayahs: [
        MajlisAyah(
          number: 284,
          text:
              'لِلَّهِ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ وَإِن تُبْدُوا مَا فِي أَنفُسِكُمْ أَوْ تُخْفُوهُ يُحَاسِبْكُم بِهِ اللَّهُ فَيَغْفِرُ لِمَن يَشَاءُ وَيُعَذِّبُ مَن يَشَاءُ وَاللَّهُ عَلَىٰ كُلِّ شَيْءٍ قَدِيرٌ',
        ),
      ],
    ),
    HaddadQuranPassage(
      id: 'hq_baqarah_285_286',
      arabicText:
          'آمَنَ الرَّسُولُ بِمَا أُنزِلَ إِلَيْهِ مِن رَّبِّهِ وَالْمُؤْمِنُونَ كُلٌّ آمَنَ بِاللَّهِ وَمَلَائِكَتِهِ وَكُتُبِهِ وَرُسُلِهِ لَا نُفَرِّقُ بَيْنَ أَحَدٍ مِّن رُّسُلِهِ وَقَالُوا سَمِعْنَا وَأَطَعْنَا غُفْرَانَكَ رَبَّنَا وَإِلَيْكَ الْمَصِيرُ ۝ لَا يُكَلِّفُ اللَّهُ نَفْسًا إِلَّا وُسْعَهَا لَهَا مَا كَسَبَتْ وَعَلَيْهَا مَا اكْتَسَبَتْ رَبَّنَا لَا تُؤَاخِذْنَا إِن نَّسِينَا أَوْ أَخْطَأْنَا رَبَّنَا وَلَا تَحْمِلْ عَلَيْنَا إِصْرًا كَمَا حَمَلْتَهُ عَلَى الَّذِينَ مِن قَبْلِنَا رَبَّنَا وَلَا تُحَمِّلْنَا مَا لَا طَاقَةَ لَنَا بِهِ وَاعْفُ عَنَّا وَاغْفِرْ لَنَا وَارْحَمْنَا أَنتَ مَوْلَانَا فَانصُرْنَا عَلَى الْقَوْمِ الْكَافِرِينَ ۝',
      ayahs: [
        MajlisAyah(
          number: 285,
          text:
              'آمَنَ الرَّسُولُ بِمَا أُنزِلَ إِلَيْهِ مِن رَّبِّهِ وَالْمُؤْمِنُونَ كُلٌّ آمَنَ بِاللَّهِ وَمَلَائِكَتِهِ وَكُتُبِهِ وَرُسُلِهِ لَا نُفَرِّقُ بَيْنَ أَحَدٍ مِّن رُّسُلِهِ وَقَالُوا سَمِعْنَا وَأَطَعْنَا غُفْرَانَكَ رَبَّنَا وَإِلَيْكَ الْمَصِيرُ',
        ),
        MajlisAyah(
          number: 286,
          text:
              'لَا يُكَلِّفُ اللَّهُ نَفْسًا إِلَّا وُسْعَهَا لَهَا مَا كَسَبَتْ وَعَلَيْهَا مَا اكْتَسَبَتْ رَبَّنَا لَا تُؤَاخِذْنَا إِن نَّسِينَا أَوْ أَخْطَأْنَا رَبَّنَا وَلَا تَحْمِلْ عَلَيْنَا إِصْرًا كَمَا حَمَلْتَهُ عَلَى الَّذِينَ مِن قَبْلِنَا رَبَّنَا وَلَا تُحَمِّلْنَا مَا لَا طَاقَةَ لَنَا بِهِ وَاعْفُ عَنَّا وَاغْفِرْ لَنَا وَارْحَمْنَا أَنتَ مَوْلَانَا فَانصُرْنَا عَلَى الْقَوْمِ الْكَافِرِينَ',
        ),
      ],
    ),
  ];

  // Pages 2–3: 18 Sequential Repeated Dhikrs with exact counts (3x, 7x, 4x, 25x)
  static const List<HaddadDhikrItem> dhikrs = [
    HaddadDhikrItem(
      id: 'hd_dhikr_1',
      indexNumber: 1,
      arabicText:
          'لَا إِلَٰهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ يُحْيِي وَيُمِيتُ وَهُوَ عَلَىٰ كُلِّ شَيْءٍ قَدِيرٌ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_2',
      indexNumber: 2,
      arabicText: 'سُبْحَانَ اللَّهِ وَالْحَمْدُ لِلَّهِ وَلَا إِلَٰهَ إِلَّا اللَّهُ وَاللَّهُ أَكْبَرُ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_3',
      indexNumber: 3,
      arabicText: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ سُبْحَانَ اللَّهِ الْعَظِيمِ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_4',
      indexNumber: 4,
      arabicText: 'رَبَّنَا اغْفِرْ لَنَا وَتُبْ عَلَيْنَا إِنَّكَ أَنتَ التَّوَّابُ الرَّحِيمُ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_5',
      indexNumber: 5,
      arabicText: 'اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ اللَّهُمَّ صَلِّ عَلَيْهِ وَسَلِّمْ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_6',
      indexNumber: 6,
      arabicText: 'أَعُوذُ بِكَلِمَاتِ اللَّهِ التَّامَّاتِ مِنْ شَرِّ مَا خَلَقَ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_7',
      indexNumber: 7,
      arabicText:
          'بِسْمِ اللَّهِ الَّذِي لَا يَضُرُّ مَعَ اسْمِهِ شَيْءٌ فِي الْأَرْضِ وَلَا فِي السَّمَاءِ وَهُوَ السَّمِيعُ الْعَلِيمُ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_8',
      indexNumber: 8,
      arabicText: 'رَضِينَا بِاللَّهِ رَبًّا وَبِالْإِسْلَامِ دِينًا وَبِمُحَمَّدٍ نَبِيًّا',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_9',
      indexNumber: 9,
      arabicText: 'بِسْمِ اللَّهِ وَالْحَمْدُ لِلَّهِ الْخَيْرُ وَالشَّرُّ بِمَشِيئَةِ اللَّهِ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_10',
      indexNumber: 10,
      arabicText: 'آمَنَّا بِاللَّهِ وَالْيَوْمِ الْآخِرِ تُبْنَا إِلَى اللَّهِ بَاطِنًا وَظَاهِرِ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_11',
      indexNumber: 11,
      arabicText: 'يَا رَبَّنَا وَاعْفُ عَنَّا وَامْحُ الَّذِي كَانَ مِنَّا',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_12',
      indexNumber: 12,
      arabicText: 'يَا ذَا الْجَلَالِ وَالْإِكْرَامِ أَمِتْنَا عَلَى دِينِ الْإِسْلَامِ',
      repeatCount: 7,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_13',
      indexNumber: 13,
      arabicText: 'يَا قَوِيُّ يَا مَتِينُ اكْفِ شَرَّ الظَّالِمِينَ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_14',
      indexNumber: 14,
      arabicText: 'أَصْلَحَ اللَّهُ أُمُورَ الْمُسْلِمِينَ صَرَفَ اللَّهُ شَرَّ الْمُؤْذِينَ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_15',
      indexNumber: 15,
      arabicText:
          'يَا عَلِيُّ يَا كَبِيرُ يَا عَلِيمُ يَا قَدِيرُ يَا سَمِيعُ يَا بَصِيرُ يَا لَطِيفُ يَا خَبِيرُ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_16',
      indexNumber: 16,
      arabicText:
          'يَا فَارِجَ الْهَمِّ وَيَا كَاشِفَ الْغَمِّ يَا مَنْ لِعَبْدِهِ يَغْفِرُ وَيَرْحَمُ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_17',
      indexNumber: 17,
      arabicText: 'أَسْتَغْفِرُ اللَّهَ رَبَّ الْبَرَايَا وَنَسْتَغْفِرُ اللَّهَ مِنَ الْخَطَايَا',
      repeatCount: 4,
    ),
    HaddadDhikrItem(
      id: 'hd_dhikr_18',
      indexNumber: 18,
      arabicText: 'فَاعْلَمْ أَنَّهُ لَا إِلَٰهَ إِلَّا اللَّهُ لَا إِلَٰهَ إِلَّا اللَّهُ',
      repeatCount: 25,
    ),
  ];

  // Page 3 bottom -> Page 4 top
  static const String tahlilAndAhlulBaytBlessing =
      'لَا إِلَٰهَ إِلَّا اللَّهُ مُحَمَّدٌ رَّسُولُ اللَّهِ ﷺ شَرَّفَ وَكَرَّمَ وَمَجَّدَ وَعَظَّمَ وَرَضِيَ اللَّهُ تَعَالَى عَنْ أَهْلِ بَيْتِهِ الطَّيِّبِينَ الطَّاهِرِينَ وَأَصْحَابِهِ الْأَكْرَمِينَ وَأَزْوَاجِهِ الطَّاهِرَاتِ أُمَّهَاتِ الْمُؤْمِنِينَ وَالتَّابِعِينَ لَهُمْ بِإِحْسَانٍ إِلَى يَوْمِ الدِّينِ. وَعَلَيْنَا مَعَهُمْ وَفِيهِمْ بِرَحْمَتِكَ يَا أَرْحَمَ الرَّاحِمِينَ ۝';

  // Page 4 rubric
  static const String muawwidhatRubricArabic =
      'سورة الإخلاص (٣) مرات وسورة الفلق والناس مرة واحدة';

  // Pages 4–5: Four Fatiha Dedication Prompts
  static const List<HaddadDedicationItem> dedications = [
    HaddadDedicationItem(
      id: 'hd_ded_1',
      indexNumber: 1,
      text:
          'لِسَيِّدِنَا الْفَقِيهِ الْمُقَدَّمِ الشَّيْخِ مُحَمَّدِ بْنِ عَلِيٍّ بَاعَلَوِي وَأُصُولِهِ وَفُرُوعِهِ وَكَافَّةِ سَادَاتِنَا آلِ بَاعَلَوِي إِنَّ اللَّهَ يُعْلِي دَرَجَاتِهِمْ وَيَنْفَعُنَا بِهِمْ وَبِعُلُومِهِمْ وَأَسْرَارِهِمْ وَأَنْوَارِهِمْ وَبَرَكَاتِهِمْ فِي الدِّينِ وَالدُّنْيَا وَالْآخِرَةِ',
    ),
    HaddadDedicationItem(
      id: 'hd_ded_2',
      indexNumber: 2,
      text:
          'ثُمَّ إِلَى حَضْرَةِ أَرْوَاحِ جَمِيعِ سَادَاتِنَا الصُّوفِيَّةِ أَيْنَمَا كَانُوا وَحَلَّتْ أَرْوَاحُهُمْ بِأَنَّ اللَّهَ يُعْلِي دَرَجَاتِهِمْ وَيَنْفَعُنَا بِهِمْ وَبِعُلُومِهِمْ وَأَسْرَارِهِمْ وَيُلْحِقُنَا بِهِمْ فِي لُطْفٍ وَخَيْرٍ وَعَافِيَةٍ',
    ),
    HaddadDedicationItem(
      id: 'hd_ded_3',
      indexNumber: 3,
      text:
          'لِصَاحِبِ الرَّاتِبِ الْكَبِيرِ الْقُطْبِ الشَّهِيرِ الْحَبِيبِ عَبْدِ اللَّهِ بْنِ عَلَوِيٍّ الْحَدَّادِ بَاعَلَوِي رَضِيَ اللَّهُ عَنْهُ وَأُصُولِهِ وَفُرُوعِهِ بِأَنَّ اللَّهَ يُعْلِي دَرَجَاتِهِمْ فِي الْجَنَّةِ',
    ),
    HaddadDedicationItem(
      id: 'hd_ded_4',
      indexNumber: 4,
      text:
          'لِكَافَّةِ عِبَادِ اللَّهِ الصَّالِحِينَ وَلِوَالِدِينَا وَلِكَافَّةِ الْمُسْلِمِينَ، إِنَّ اللَّهَ يَغْفِرُ لَهُمْ وَيَرْحَمُهُمْ وَيُسْكِنُهُمْ فِي الْجَنَّةِ وَيُصْلِحُ أُمُورَ الْمُسْلِمِينَ وَيَكْفِيهِمْ شَرَّ الْمُؤْذِينَ وَيَتَقَبَّلُ مِنَّا وَمِنْكُمْ وَيَرْزُقُنَا وَإِيَّاكُمْ حُسْنَ الْخَاتِمَةِ عِنْدَ الْمَوْتِ فِي خَيْرٍ وَلُطْفٍ وَعَافِيَةٍ وَإِلَى حَضْرَةِ النَّبِيِّ مُحَمَّدٍ ﷺ',
    ),
  ];

  // Page 5: Closing Dua + 2 Three-Time Refrains inside the Dua
  static const String closingDuaTitleArabic = 'دُعَاءُ';
  static const String closingDuaBodyArabic =
      'اَلْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝ حَمْدًا يُوَافِي نِعَمَهُ وَيُكَافِئُ مَزِيدَهُ ۝ اَللَّهُمَّ صَلِّ عَلَى سَيِّدِنَا مُحَمَّدٍ وَآلِهِ وَصَحْبِهِ وَسَلِّمْ ۝ اَللَّهُمَّ إِنَّا نَسْأَلُكَ بِحَقِّ الْفَاتِحَةِ الْمُعَظَّمَةِ وَالسَّبْعِ الْمَثَانِي أَنْ تَفْتَحَ لَنَا كُلَّ خَيْرٍ وَأَنْ تَتَفَضَّلَ عَلَيْنَا بِكُلِّ خَيْرٍ وَأَنْ تَجْعَلَنَا مِنْ أَهْلِ الْخَيْرِ ۝ وَأَنْ تُعَامِلَنَا يَا مَوْلَانَا مُعَامَلَتَكَ لِأَهْلِ الْخَيْرِ ۝ وَأَنْ تَحْفَظَنَا فِي أَدْيَانِنَا وَأَنْفُسِنَا وَأَهْلِينَا وَأَوْلَادِنَا وَأَصْحَابِنَا مِنْ كُلِّ مِحْنَةٍ وَفِتْنَةٍ وَبُؤْسٍ وَضَيْرٍ ۝ إِنَّكَ وَلِيٌّ لِكُلِّ خَيْرٍ ۝ وَمُتَفَضِّلٌ بِكُلِّ خَيْرٍ ۝ وَمُعْطٍ لِكُلِّ خَيْرٍ ۝';

  static const List<HaddadDhikrItem> closingDuaRefrains = [
    HaddadDhikrItem(
      id: 'hd_dua_ref_1',
      indexNumber: 1,
      arabicText: 'يَا أَرْحَمَ الرَّاحِمِينَ',
      repeatCount: 3,
    ),
    HaddadDhikrItem(
      id: 'hd_dua_ref_2',
      indexNumber: 2,
      arabicText: 'اَللَّهُمَّ إِنَّا نَسْأَلُكَ رِضَاكَ وَالْجَنَّةَ وَنَعُوذُ بِكَ مِنْ سُخْطِكَ وَالنَّارِ',
      repeatCount: 3,
    ),
  ];

  // Page 5 bottom: 3 Two-Column Baith Couplets (each 3x)
  static const List<HaddadBaithItem> closingBaiths = [
    HaddadBaithItem(
      id: 'hd_baith_1',
      indexNumber: 1,
      right: 'يَا عَالِمَ السِّرِّ مِنَّا لَا تَهْتِكِ السِّتْرَ عَنَّا',
      left: 'وَعَافِنَا وَاعْفُ عَنَّا وَكُنْ لَنَا حَيْثُ كُنَّا',
      repeatCount: 3,
    ),
    HaddadBaithItem(
      id: 'hd_baith_2',
      indexNumber: 2,
      right: 'يَا رَبِّ هَيِّئْ لَنَا مِنْ أَمْرِنَا رَشَدًا',
      left: 'وَاجْعَلْ مَعُونَتَكَ الْحُسْنَى لَنَا مَدَدًا',
      repeatCount: 3,
    ),
    HaddadBaithItem(
      id: 'hd_baith_3',
      indexNumber: 3,
      right: 'يَا حَيُّ يَا قَيُّومُ أَحْيِ الْقُلُوبَ تَحْيَ',
      left: 'وَأَصْلِحْ لَنَا الْأَعْمَالَ فِي الدِّينِ وَالدُّنْيَا',
      repeatCount: 3,
    ),
  ];

  // Page 5 final line (10x)
  static const HaddadDhikrItem finalSalawat = HaddadDhikrItem(
    id: 'hd_final_salawat',
    indexNumber: 19,
    arabicText: 'صَلَّى اللَّهُ عَلَى مُحَمَّدٍ صَلَّى اللَّهُ عَلَيْهِ وَسَلَّمْ',
    repeatCount: 10,
  );

  static String formatClosingDuaPlainText() {
    final buf = StringBuffer()
      ..writeln(closingDuaTitleArabic)
      ..writeln(closingDuaBodyArabic);
    for (final r in closingDuaRefrains) {
      buf.write('${r.toPlainText()} ');
    }
    return buf.toString().trimRight();
  }

  static String formatFullPlainText() {
    final parts = <String>[
      '$bookletTitleArabic ($bookletSubtitleArabic)\n$basmalah',
      openingQuranPassages.map((p) => p.toPlainText()).join('\n\n'),
      dhikrs.map((d) => d.toPlainText()).join('\n'),
      tahlilAndAhlulBaytBlessing,
      '$muawwidhatRubricArabic\n\n${MajlisunnoorCatalog.closingIkhlas.toPlainText()}\n\n${MajlisunnoorCatalog.closingFalaq.toPlainText()}\n\n${MajlisunnoorCatalog.closingNas.toPlainText()}',
      dedications.map((d) => d.toPlainText()).join('\n\n'),
      formatClosingDuaPlainText(),
      closingBaiths.map((b) => b.toPlainText()).join('\n'),
      finalSalawat.toPlainText(),
    ];
    return parts.join('\n\n────────────────────\n\n');
  }
}
