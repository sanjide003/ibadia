import 'majlisunnoor_baith_data.dart';

class MajlisAyah {
  final int number;
  final String text;

  const MajlisAyah({
    required this.number,
    required this.text,
  });
}

class MajlisSurahBlock {
  final String id;
  final String titleArabic;
  final String? basmalah;
  final List<MajlisAyah> ayahs;
  final int repeatCount;
  final String? repeatLabelArabic;

  const MajlisSurahBlock({
    required this.id,
    required this.titleArabic,
    this.basmalah,
    required this.ayahs,
    this.repeatCount = 1,
    this.repeatLabelArabic,
  });

  String toPlainText() {
    final buf = StringBuffer();
    if (titleArabic.isNotEmpty) {
      buf.write(titleArabic);
      if (repeatCount > 1) {
        buf.write(' (${MajlisunnoorCatalog.toArabicDigits(repeatCount)})');
      }
      buf.writeln();
    }
    if (basmalah != null && basmalah!.isNotEmpty) {
      buf.writeln(basmalah);
    }
    final verses = ayahs
        .map((a) => '${a.text} ﴿${MajlisunnoorCatalog.toArabicDigits(a.number)}﴾')
        .join(' ');
    buf.write(verses);
    if (repeatLabelArabic != null && repeatLabelArabic!.isNotEmpty) {
      buf.write(' ($repeatLabelArabic)');
    }
    return buf.toString();
  }
}

class MajlisDuaBlock {
  final String id;
  final String titleArabic;
  final String text;
  final String? closingCalligraphyArabic;

  const MajlisDuaBlock({
    required this.id,
    required this.titleArabic,
    required this.text,
    this.closingCalligraphyArabic,
  });

  String toPlainText() {
    final buf = StringBuffer();
    buf.writeln(titleArabic);
    buf.write(text);
    if (closingCalligraphyArabic != null &&
        closingCalligraphyArabic!.isNotEmpty) {
      buf.writeln();
      buf.write(closingCalligraphyArabic);
    }
    return buf.toString();
  }
}

class MajlisSectionMeta {
  final String id;
  final String jumpLabelArabic;
  final int? repeatCount;

  const MajlisSectionMeta({
    required this.id,
    required this.jumpLabelArabic,
    this.repeatCount,
  });
}

class MajlisunnoorCatalog {
  MajlisunnoorCatalog._();

  static const String bookletTitleArabic = 'مَجْلِسُ النُّورْ';
  static const String basmalah = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';

  static String toArabicDigits(int value) {
    const digits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    return value
        .toString()
        .split('')
        .map((ch) => digits[int.parse(ch)])
        .join();
  }

  static const List<MajlisSectionMeta> sections = [
    MajlisSectionMeta(
      id: 'sec_opening_surahs',
      jumpLabelArabic: 'الفاتحة (٧)',
      repeatCount: 7,
    ),
    MajlisSectionMeta(
      id: 'sec_opening_dua',
      jumpLabelArabic: 'الدعاء',
    ),
    MajlisSectionMeta(
      id: 'sec_badriyyeen_baith',
      jumpLabelArabic: 'أسماء البدريين',
    ),
    MajlisSectionMeta(
      id: 'sec_yaseen',
      jumpLabelArabic: 'سورة يس',
    ),
    MajlisSectionMeta(
      id: 'sec_concluding_surahs',
      jumpLabelArabic: 'الإخلاص (٣)',
      repeatCount: 3,
    ),
    MajlisSectionMeta(
      id: 'sec_closing_dua',
      jumpLabelArabic: 'الدعاء الختامي',
    ),
  ];

  static const List<MajlisAyah> _fatihaAyahs = [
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
  ];

  static const List<MajlisAyah> _ikhlasAyahs = [
    MajlisAyah(number: 1, text: 'قُلْ هُوَ اللَّهُ أَحَدٌ'),
    MajlisAyah(number: 2, text: 'اللَّهُ الصَّمَدُ'),
    MajlisAyah(number: 3, text: 'لَمْ يَلِدْ وَلَمْ يُولَدْ'),
    MajlisAyah(number: 4, text: 'وَلَمْ يَكُنْ لَهُ كُفُوًا أَحَدٌ'),
  ];

  static const List<MajlisAyah> _falaqAyahs = [
    MajlisAyah(number: 1, text: 'قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ'),
    MajlisAyah(number: 2, text: 'مِنْ شَرِّ مَا خَلَقَ'),
    MajlisAyah(number: 3, text: 'وَمِنْ شَرِّ غَاسِقٍ إِذَا وَقَبَ'),
    MajlisAyah(number: 4, text: 'وَمِنْ شَرِّ النَّفَّاثَاتِ فِي الْعُقَدِ'),
    MajlisAyah(number: 5, text: 'وَمِنْ شَرِّ حَاسِدٍ إِذَا حَسَدَ'),
  ];

  static const List<MajlisAyah> _nasAyahs = [
    MajlisAyah(number: 1, text: 'قُلْ أَعُوذُ بِرَبِّ النَّاسِ'),
    MajlisAyah(number: 2, text: 'مَلِكِ النَّاسِ'),
    MajlisAyah(number: 3, text: 'إِلَٰهِ النَّاسِ'),
    MajlisAyah(number: 4, text: 'مِنْ شَرِّ الْوَسْوَاسِ الْخَنَّاسِ'),
    MajlisAyah(number: 5, text: 'الَّذِي يُوَسْوِسُ فِي صُدُورِ النَّاسِ'),
    MajlisAyah(number: 6, text: 'مِنَ الْجِنَّةِ وَالنَّاسِ'),
  ];

  // Page 1: Al-Fatiha (7x)
  static const MajlisSurahBlock openingFatiha = MajlisSurahBlock(
    id: 'surah_fatiha_7x',
    titleArabic: 'سُورَةُ الْفَاتِحَةِ',
    repeatCount: 7,
    ayahs: _fatihaAyahs,
  );

  // Page 1: Al-Ikhlas (1x)
  static const MajlisSurahBlock openingIkhlas = MajlisSurahBlock(
    id: 'surah_ikhlas_open',
    titleArabic: 'سُورَةُ الْإِخْلَاصِ',
    basmalah: basmalah,
    repeatCount: 1,
    ayahs: _ikhlasAyahs,
  );

  // Page 1: Al-Falaq (1x)
  static const MajlisSurahBlock openingFalaq = MajlisSurahBlock(
    id: 'surah_falaq_open',
    titleArabic: 'سُورَةُ الْفَلَقِ',
    basmalah: basmalah,
    repeatCount: 1,
    ayahs: _falaqAyahs,
  );

  // Page 2: An-Nas (1x)
  static const MajlisSurahBlock openingNas = MajlisSurahBlock(
    id: 'surah_nas_open',
    titleArabic: 'سُورَةُ النَّاسِ',
    basmalah: basmalah,
    repeatCount: 1,
    ayahs: _nasAyahs,
  );

  // Page 2: Opening Dua
  static const MajlisDuaBlock openingDua = MajlisDuaBlock(
    id: 'dua_opening',
    titleArabic: 'دُعَاءُ',
    text:
        'لَكَ الْحَمْدُ يَا رَبِّ يَا اَللَّهُ يَا مَعْبُودُ ۝ اَللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى رَسُولِكَ سَيِّدِنَا مُحَمَّدٍ وَعَلَى آلِ سَيِّدِنَا مُحَمَّدٍ ۝ اَللَّهُمَّ أَوْصِلْ مِثْلَ ثَوَابِ مَا قَرَأْنَاهُ هَذِهِ هَدِيَّةً وَاصِلَةً زَكِيَّةً وَرَحْمَةً نَازِلَةً وَبَرَكَةً بَاهِيَةً إِلَى حَضْرَةِ النَّبِيِّ الْمُصْطَفَى مُحَمَّدٍ صَلَّى اللَّهُ عَلَيْهِ وَسَلَّمَ وَإِلَى أَرْوَاحِ السَّادَاتِ الْبَدْرِيِّينَ رِضْوَانُ اللَّهِ تَعَالَى عَنْهُمْ أَجْمَعِينَ ۝ اَللَّهُمَّ شَفِّعْهُمْ فِينَا يَا أَرْحَمَ الرَّاحِمِينَ ۝ اَللَّهُمَّ بَلِّغْهُمْ مِنَّا السَّلَامَ اَللَّهُمَّ رَبَّنَا آتِنَا فِي الدُّنْيَا حَسَنَةً وَفِي الْآخِرَةِ حَسَنَةً وَقِنَا عَذَابَ النَّارِ ۝ اَللَّهُمَّ اغْفِرْ لَنَا وَلِوَالِدِينَا وَلِمَشَايِخِنَا وَلِأَسَاتِذَتِنَا وَلِأَزْوَاجِنَا وَلِأَصْحَابِنَا وَلِجَمِيعِ الْمُسْلِمِينَ وَالْمُؤْمِنِينَ بِبَرَكَاتِهِمْ وَكَرَامَاتِهِمْ يَا أَرْحَمَ الرَّاحِمِينَ ۝ آمِينَ ۝',
  );

  // Page 14: Al-Fatiha before Surah Yaseen (1x)
  static const MajlisSurahBlock preYaseenFatiha = MajlisSurahBlock(
    id: 'surah_fatiha_pre_yaseen',
    titleArabic: 'سُورَةُ الْفَاتِحَةِ',
    repeatCount: 1,
    ayahs: _fatihaAyahs,
  );

  // Pages 14–20: Surah Yaseen (1–83)
  static const MajlisSurahBlock surahYaseen = MajlisSurahBlock(
    id: 'surah_yaseen',
    titleArabic: 'سُورَةُ يٰسٓ',
    basmalah: basmalah,
    repeatCount: 1,
    ayahs: [
      MajlisAyah(number: 1, text: 'يسٓ'),
      MajlisAyah(number: 2, text: 'وَالْقُرْآنِ الْحَكِيمِ'),
      MajlisAyah(number: 3, text: 'إِنَّكَ لَمِنَ الْمُرْسَلِينَ'),
      MajlisAyah(number: 4, text: 'عَلَىٰ صِرَاطٍ مُّسْتَقِيمٍ'),
      MajlisAyah(number: 5, text: 'تَنزِيلَ الْعَزِيزِ الرَّحِيمِ'),
      MajlisAyah(
        number: 6,
        text: 'لِتُنذِرَ قَوْمًا مَّا أُنذِرَ آبَاؤُهُمْ فَهُمْ غَافِلُونَ',
      ),
      MajlisAyah(
        number: 7,
        text: 'لَقَدْ حَقَّ الْقَوْلُ عَلَىٰ أَكْثَرِهِمْ فَهُمْ لَا يُؤْمِنُونَ',
      ),
      MajlisAyah(
        number: 8,
        text:
            'إِنَّا جَعَلْنَا فِي أَعْنَاقِهِمْ أَغْلَالًا فَهِيَ إِلَى الْأَذْقَانِ فَهُم مُّقْمَحُونَ',
      ),
      MajlisAyah(
        number: 9,
        text:
            'وَجَعَلْنَا مِن بَيْنِ أَيْدِيهِمْ سَدًّا وَمِنْ خَلْفِهِمْ سَدًّا فَأَغْشَيْنَاهُمْ فَهُمْ لَا يُبْصِرُونَ',
      ),
      MajlisAyah(
        number: 10,
        text:
            'وَسَوَاءٌ عَلَيْهِمْ أَأَنذَرْتَهُمْ أَمْ لَمْ تُنذِرْهُمْ لَا يُؤْمِنُونَ',
      ),
      MajlisAyah(
        number: 11,
        text:
            'إِنَّمَا تُنذِرُ مَنِ اتَّبَعَ الذِّكْرَ وَخَشِيَ الرَّحْمَٰنَ بِالْغَيْبِ ۖ فَبَشِّرْهُ بِمَغْفِرَةٍ وَأَجْرٍ كَرِيمٍ',
      ),
      MajlisAyah(
        number: 12,
        text:
            'إِنَّا نَحْنُ نُحْيِي الْمَوْتَىٰ وَنَكْتُبُ مَا قَدَّمُوا وَآثَارَهُمْ ۚ وَكُلَّ شَيْءٍ أَحْصَيْنَاهُ فِي إِمَامٍ مُّبِينٍ',
      ),
      MajlisAyah(
        number: 13,
        text:
            'وَاضْرِبْ لَهُم مَّثَلًا أَصْحَابَ الْقَرْيَةِ إِذْ جَاءَهَا الْمُرْسَلُونَ',
      ),
      MajlisAyah(
        number: 14,
        text:
            'إِذْ أَرْسَلْنَا إِلَيْهِمُ اثْنَيْنِ فَكَذَّبُوهُمَا فَعَزَّزْنَا بِثَالِثٍ فَقَالُوا إِنَّا إِلَيْكُم مُّرْسَلُونَ',
      ),
      MajlisAyah(
        number: 15,
        text:
            'قَالُوا مَا أَنتُمْ إِلَّا بَشَرٌ مِّثْلُنَا وَمَا أَنزَلَ الرَّحْمَٰنُ مِن شَيْءٍ إِنْ أَنتُمْ إِلَّا تَكْذِبُونَ',
      ),
      MajlisAyah(
        number: 16,
        text: 'قَالُوا رَبُّنَا يَعْلَمُ إِنَّا إِلَيْكُمْ لَمُرْسَلُونَ',
      ),
      MajlisAyah(number: 17, text: 'وَمَا عَلَيْنَا إِلَّا الْبَلَاغُ الْمُبِينُ'),
      MajlisAyah(
        number: 18,
        text:
            'قَالُوا إِنَّا تَطَيَّرْنَا بِكُمْ ۖ لَئِن لَّمْ تَنتَهُوا لَنَرْجُمَنَّكُمْ وَلَيَمَسَّنَّكُم مِّنَّا عَذَابٌ أَلِيمٌ',
      ),
      MajlisAyah(
        number: 19,
        text:
            'قَالُوا طَائِرُكُم مَّعَكُمْ ۚ أَئِن ذُكِّرْتُم ۚ بَلْ أَنتُمْ قَوْمٌ مُّسْرِفُونَ',
      ),
      MajlisAyah(
        number: 20,
        text:
            'وَجَاءَ مِنْ أَقْصَى الْمَدِينَةِ رَجُلٌ يَسْعَىٰ قَالَ يَا قَوْمِ اتَّبِعُوا الْمُرْسَلِينَ',
      ),
      MajlisAyah(
        number: 21,
        text: 'اتَّبِعُوا مَن لَّا يَسْأَلُكُمْ أَجْرًا وَهُم مُّهْتَدُونَ',
      ),
      MajlisAyah(
        number: 22,
        text: 'وَمَا لِيَ لَا أَعْبُدُ الَّذِي فَطَرَنِي وَإِلَيْهِ تُرْجَعُونَ',
      ),
      MajlisAyah(
        number: 23,
        text:
            'أَأَتَّخِذُ مِن دُونِهِ آلِهَةً إِن يُرِدْنِ الرَّحْمَٰنُ بِضُرٍّ لَّا تُغْنِ عَنِّي شَفَاعَتُهُمْ شَيْئًا وَلَا يُنقِذُونِ',
      ),
      MajlisAyah(number: 24, text: 'إِنِّي إِذًا لَّفِي ضَلَالٍ مُّبِينٍ'),
      MajlisAyah(number: 25, text: 'إِنِّي آمَنتُ بِرَبِّكُمْ فَاسْمَعُونِ'),
      MajlisAyah(
        number: 26,
        text: 'قِيلَ ادْخُلِ الْجَنَّةَ ۖ قَالَ يَا لَيْتَ قَوْمِي يَعْلَمُونَ',
      ),
      MajlisAyah(
        number: 27,
        text: 'بِمَا غَفَرَ لِي رَبِّي وَجَعَلَنِي مِنَ الْمُكْرَمِينَ',
      ),
      MajlisAyah(
        number: 28,
        text:
            'وَمَا أَنزَلْنَا عَلَىٰ قَوْمِهِ مِن بَعْدِهِ مِن جُندٍ مِّنَ السَّمَاءِ وَمَا كُنَّا مُنزِلِينَ',
      ),
      MajlisAyah(
        number: 29,
        text: 'إِن كَانَتْ إِلَّا صَيْحَةً وَاحِدَةً فَإِذَا هُمْ خَامِدُونَ',
      ),
      MajlisAyah(
        number: 30,
        text:
            'يَا حَسْرَةً عَلَى الْعِبَادِ ۚ مَا يَأْتِيهِم مِّن رَّسُولٍ إِلَّا كَانُوا بِهِ يَسْتَهْزِئُونَ',
      ),
      MajlisAyah(
        number: 31,
        text:
            'أَلَمْ يَرَوْا كَمْ أَهْلَكْنَا قَبْلَهُم مِّنَ الْقُرُونِ أَنَّهُمْ إِلَيْهِمْ لَا يَرْجِعُونَ',
      ),
      MajlisAyah(
        number: 32,
        text: 'وَإِن كُلٌّ لَّمَّا جَمِيعٌ لَّدَيْنَا مُحْضَرُونَ',
      ),
      MajlisAyah(
        number: 33,
        text:
            'وَآيَةٌ لَّهُمُ الْأَرْضُ الْمَيْتَةُ أَحْيَيْنَاهَا وَأَخْرَجْنَا مِنْهَا حَبًّا فَمِنْهُ يَأْكُلُونَ',
      ),
      MajlisAyah(
        number: 34,
        text:
            'وَجَعَلْنَا فِيهَا جَنَّاتٍ مِّن نَّخِيلٍ وَأَعْنَابٍ وَفَجَّرْنَا فِيهَا مِنَ الْعُيُونِ',
      ),
      MajlisAyah(
        number: 35,
        text:
            'لِيَأْكُلُوا مِن ثَمَرِهِ وَمَا عَمِلَتْهُ أَيْدِيهِمْ ۖ أَفَلَا يَشْكُرُونَ',
      ),
      MajlisAyah(
        number: 36,
        text:
            'سُبْحَانَ الَّذِي خَلَقَ الْأَزْوَاجَ كُلَّهَا مِمَّا تُنبِتُ الْأَرْضُ وَمِنْ أَنفُسِهِمْ وَمِمَّا لَا يَعْلَمُونَ',
      ),
      MajlisAyah(
        number: 37,
        text:
            'وَآيَةٌ لَّهُمُ اللَّيْلُ نَسْلَخُ مِنْهُ النَّهَارَ فَإِذَا هُم مُّظْلِمُونَ',
      ),
      MajlisAyah(
        number: 38,
        text:
            'وَالشَّمْسُ تَجْرِي لِمُسْتَقَرٍّ لَّهَا ۚ ذَٰلِكَ تَقْدِيرُ الْعَزِيزِ الْعَلِيمِ',
      ),
      MajlisAyah(
        number: 39,
        text: 'وَالْقَمَرَ قَدَّرْنَاهُ مَنَازِلَ حَتَّىٰ عَادَ كَالْعُرْجُونِ الْقَدِيمِ',
      ),
      MajlisAyah(
        number: 40,
        text:
            'لَا الشَّمْسُ يَنبَغِي لَهَا أَن تُدْرِكَ الْقَمَرَ وَلَا اللَّيْلُ سَابِقُ النَّهَارِ ۚ وَكُلٌّ فِي فَلَكٍ يَسْبَحُونَ',
      ),
      MajlisAyah(
        number: 41,
        text: 'وَآيَةٌ لَّهُمْ أَنَّا حَمَلْنَا ذُرِّيَّتَهُمْ فِي الْفُلْكِ الْمَشْحُونِ',
      ),
      MajlisAyah(number: 42, text: 'وَخَلَقْنَا لَهُم مِّن مِّثْلِهِ مَا يَرْكَبُونَ'),
      MajlisAyah(
        number: 43,
        text: 'وَإِن نَّشَأْ نُغْرِقْهُمْ فَلَا صَرِيخَ لَهُمْ وَلَا هُمْ يُنقَذُونَ',
      ),
      MajlisAyah(number: 44, text: 'إِلَّا رَحْمَةً مِّنَّا وَمَتَاعًا إِلَىٰ حِينٍ'),
      MajlisAyah(
        number: 45,
        text:
            'وَإِذَا قِيلَ لَهُمُ اتَّقُوا مَا بَيْنَ أَيْدِيكُمْ وَمَا خَلْفَكُمْ لَعَلَّكُمْ تُرْحَمُونَ',
      ),
      MajlisAyah(
        number: 46,
        text:
            'وَمَا تَأْتِيهِم مِّنْ آيَةٍ مِّنْ آيَاتِ رَبِّهِمْ إِلَّا كَانُوا عَنْهَا مُعْرِضِينَ',
      ),
      MajlisAyah(
        number: 47,
        text:
            'وَإِذَا قِيلَ لَهُمْ أَنفِقُوا مِمَّا رَزَقَكُمُ اللَّهُ قَالَ الَّذِينَ كَفَرُوا لِلَّذِينَ آمَنُوا أَنُطْعِمُ مَن لَّوْ يَشَاءُ اللَّهُ أَطْعَمَهُ إِنْ أَنتُمْ إِلَّا فِي ضَلَالٍ مُّبِينٍ',
      ),
      MajlisAyah(
        number: 48,
        text: 'وَيَقُولُونَ مَتَىٰ هَٰذَا الْوَعْدُ إِن كُنتُمْ صَادِقِينَ',
      ),
      MajlisAyah(
        number: 49,
        text: 'مَا يَنظُرُونَ إِلَّا صَيْحَةً وَاحِدَةً تَأْخُذُهُمْ وَهُمْ يَخِصِّمُونَ',
      ),
      MajlisAyah(
        number: 50,
        text: 'فَلَا يَسْتَطِيعُونَ تَوْصِيَةً وَلَا إِلَىٰ أَهْلِهِمْ يَرْجِعُونَ',
      ),
      MajlisAyah(
        number: 51,
        text: 'وَنُفِخَ فِي الصُّورِ فَإِذَا هُم مِّنَ الْأَجْدَاثِ إِلَىٰ رَبِّهِمْ يَنسِلُونَ',
      ),
      MajlisAyah(
        number: 52,
        text:
            'قَالُوا يَا وَيْلَنَا مَن بَعَثَنَا مِن مَّرْقَدِنَا ۜ ۗ هَٰذَا مَا وَعَدَ الرَّحْمَٰنُ وَصَدَقَ الْمُرْسَلُونَ',
      ),
      MajlisAyah(
        number: 53,
        text: 'إِن كَانَتْ إِلَّا صَيْحَةً وَاحِدَةً فَإِذَا هُمْ جَمِيعٌ لَّدَيْنَا مُحْضَرُونَ',
      ),
      MajlisAyah(
        number: 54,
        text: 'فَالْيَوْمَ لَا تُظْلَمُ نَفْسٌ شَيْئًا وَلَا تُجْزَوْنَ إِلَّا مَا كُنتُمْ تَعْمَلُونَ',
      ),
      MajlisAyah(
        number: 55,
        text: 'إِنَّ أَصْحَابَ الْجَنَّةِ الْيَوْمَ فِي شُغُلٍ فَاكِهُونَ',
      ),
      MajlisAyah(
        number: 56,
        text: 'هُمْ وَأَزْوَاجُهُمْ فِي ظِلَالٍ عَلَى الْأَرَائِكِ مُتَّكِئُونَ',
      ),
      MajlisAyah(number: 57, text: 'لَهُمْ فِيهَا فَاكِهَةٌ وَلَهُم مَّا يَدَّعُونَ'),
      MajlisAyah(number: 58, text: 'سَلَامٌ قَوْلًا مِّن رَّبٍّ رَّحِيمٍ'),
      MajlisAyah(number: 59, text: 'وَامْتَازُوا الْيَوْمَ أَيُّهَا الْمُجْرِمُونَ'),
      MajlisAyah(
        number: 60,
        text:
            'أَلَمْ أَعْهَدْ إِلَيْكُمْ يَا بَنِي آدَمَ أَن لَّا تَعْبُدُوا الشَّيْطَانَ ۖ إِنَّهُ لَكُمْ عَدُوٌّ مُّبِينٌ',
      ),
      MajlisAyah(
        number: 61,
        text: 'وَأَنِ اعْبُدُونِي ۚ هَٰذَا صِرَاطٌ مُّسْتَقِيمٌ',
      ),
      MajlisAyah(
        number: 62,
        text: 'وَلَقَدْ أَضَلَّ مِنكُمْ جِبِلًّا كَثِيرًا ۖ أَفَلَمْ تَكُونُوا تَعْقِلُونَ',
      ),
      MajlisAyah(number: 63, text: 'هَٰذِهِ جَهَنَّمُ الَّتِي كُنتُمْ تُوعَدُونَ'),
      MajlisAyah(number: 64, text: 'اصْلَوْهَا الْيَوْمَ بِمَا كُنتُمْ تَكْفُرُونَ'),
      MajlisAyah(
        number: 65,
        text:
            'الْيَوْمَ نَخْتِمُ عَلَىٰ أَفْوَاهِهِمْ وَتُكَلِّمُنَا أَيْدِيهِمْ وَتَشْهَدُ أَرْجُلُهُم بِمَا كَانُوا يَكْسِبُونَ',
      ),
      MajlisAyah(
        number: 66,
        text:
            'وَلَوْ نَشَاءُ لَطَمَسْنَا عَلَىٰ أَعْيُنِهِمْ فَاسْتَبَقُوا الصِّرَاطَ فَأَنَّىٰ يُبْصِرُونَ',
      ),
      MajlisAyah(
        number: 67,
        text:
            'وَلَوْ نَشَاءُ لَمَسَخْنَاهُمْ عَلَىٰ مَكَانَتِهِمْ فَمَا اسْتَطَاعُوا مُضِيًّا وَلَا يَرْجِعُونَ',
      ),
      MajlisAyah(
        number: 68,
        text: 'وَمَن نُّعَمِّرْهُ نُنَكِّسْهُ فِي الْخَلْقِ ۖ أَفَلَا يَعْقِلُونَ',
      ),
      MajlisAyah(
        number: 69,
        text:
            'وَمَا عَلَّمْنَاهُ الشِّعْرَ وَمَا يَنبَغِي لَهُ ۚ إِنْ هُوَ إِلَّا ذِكْرٌ وَقُرْآنٌ مُّبِينٌ',
      ),
      MajlisAyah(
        number: 70,
        text: 'لِّيُنذِرَ مَن كَانَ حَيًّا وَيَحِقَّ الْقَوْلُ عَلَى الْكَافِرِينَ',
      ),
      MajlisAyah(
        number: 71,
        text:
            'أَوَلَمْ يَرَوْا أَنَّا خَلَقْنَا لَهُم مِّمَّا عَمِلَتْ أَيْدِينَا أَنْعَامًا فَهُمْ لَهَا مَالِكُونَ',
      ),
      MajlisAyah(
        number: 72,
        text: 'وَذَلَّلْنَاهَا لَهُمْ فَمِنْهَا رَكُوبُهُمْ وَمِنْهَا يَأْكُلُونَ',
      ),
      MajlisAyah(
        number: 73,
        text: 'وَلَهُمْ فِيهَا مَنَافِعُ وَمَشَارِبُ ۖ أَفَلَا يَشْكُرُونَ',
      ),
      MajlisAyah(
        number: 74,
        text: 'وَاتَّخَذُوا مِن دُونِ اللَّهِ آلِهَةً لَّعَلَّهُمْ يُنصَرُونَ',
      ),
      MajlisAyah(
        number: 75,
        text: 'لَا يَسْتَطِيعُونَ نَصْرَهُمْ وَهُمْ لَهُمْ جُندٌ مُّحْضَرُونَ',
      ),
      MajlisAyah(
        number: 76,
        text: 'فَلَا يَحْزُنكَ قَوْلُهُمْ ۘ إِنَّا نَعْلَمُ مَا يُسِرُّونَ وَمَا يُعْلِنُونَ',
      ),
      MajlisAyah(
        number: 77,
        text:
            'أَوَلَمْ يَرَ الْإِنسَانُ أَنَّا خَلَقْنَاهُ مِن نُّطْفَةٍ فَإِذَا هُوَ خَصِيمٌ مُّبِينٌ',
      ),
      MajlisAyah(
        number: 78,
        text:
            'وَضَرَبَ لَنَا مَثَلًا وَنَسِيَ خَلْقَهُ ۖ قَالَ مَن يُحْيِي الْعِظَامَ وَهِيَ رَمِيمٌ',
      ),
      MajlisAyah(
        number: 79,
        text:
            'قُلْ يُحْيِيهَا الَّذِي أَنشَأَهَا أَوَّلَ مَرَّةٍ ۖ وَهُوَ بِكُلِّ خَلْقٍ عَلِيمٌ',
      ),
      MajlisAyah(
        number: 80,
        text:
            'الَّذِي جَعَلَ لَكُم مِّنَ الشَّجَرِ الْأَخْضَرِ نَارًا فَإِذَا أَنتُم مِّنْهُ تُوقِدُونَ',
      ),
      MajlisAyah(
        number: 81,
        text:
            'أَوَلَيْسَ الَّذِي خَلَقَ السَّمَاوَاتِ وَالْأَرْضَ بِقَادِرٍ عَلَىٰ أَن يَخْلُقَ مِثْلَهُم ۚ بَلَىٰ وَهُوَ الْخَلَّاقُ الْعَلِيمُ',
      ),
      MajlisAyah(
        number: 82,
        text: 'إِنَّمَا أَمْرُهُ إِذَا أَرَادَ شَيْئًا أَن يَقُولَ لَهُ كُن فَيَكُونُ',
      ),
      MajlisAyah(
        number: 83,
        text: 'فَسُبْحَانَ الَّذِي بِيَدِهِ مَلَكُوتُ كُلِّ شَيْءٍ وَإِلَيْهِ تُرْجَعُونَ',
      ),
    ],
  );

  // Page 20 bottom: Concluding Al-Ikhlas (3x), Al-Falaq (1x), An-Nas (1x)
  static const MajlisSurahBlock closingIkhlas = MajlisSurahBlock(
    id: 'surah_ikhlas_3x',
    titleArabic: 'سُورَةُ الْإِخْلَاصِ',
    basmalah: basmalah,
    repeatCount: 3,
    repeatLabelArabic: 'ثَلَاثَ مَرَّاتٍ',
    ayahs: _ikhlasAyahs,
  );

  static const MajlisSurahBlock closingFalaq = MajlisSurahBlock(
    id: 'surah_falaq_close',
    titleArabic: 'سُورَةُ الْفَلَقِ',
    basmalah: basmalah,
    repeatCount: 1,
    ayahs: _falaqAyahs,
  );

  static const MajlisSurahBlock closingNas = MajlisSurahBlock(
    id: 'surah_nas_close',
    titleArabic: 'سُورَةُ النَّاسِ',
    basmalah: basmalah,
    repeatCount: 1,
    ayahs: _nasAyahs,
  );

  // Pages 21–22: Closing Dua
  static const MajlisDuaBlock closingDua = MajlisDuaBlock(
    id: 'dua_closing',
    titleArabic: 'دُعَاءُ',
    text:
        'اَلْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝ اَللَّهُمَّ صَلِّ عَلَى سَيِّدِنَا مُحَمَّدٍ وَعَلَى آلِ سَيِّدِنَا مُحَمَّدٍ ۝ صَلَاةً تُنْجِينَا بِهَا مِنْ جَمِيعِ الْأَهْوَالِ وَالْبَلِيَّاتِ ۝ وَتُسَلِّمُنَا بِهَا مِنْ جَمِيعِ الْأَسْقَامِ وَالْآفَاتِ ۝ وَتُطَهِّرُنَا بِهَا مِنْ جَمِيعِ السَّيِّئَاتِ ۝ وَتَغْفِرُ لَنَا بِهَا جَمِيعَ الْخَطِيئَاتِ ۝ وَتَقْضِي لَنَا بِهَا جَمِيعَ الْحَاجَاتِ وَتَرْفَعُنَا بِهَا عِنْدَكَ أَعْلَى الدَّرَجَاتِ ۝ وَتُبَلِّغُنَا بِهَا أَقْصَى الْغَايَاتِ مِنْ جَمِيعِ الْخَيْرَاتِ فِي الْحَيَاةِ وَبَعْدَ الْمَمَاتِ ۝ اَللَّهُمَّ إِنَّا نَتَوَسَّلُ إِلَيْكَ بِاسْمِكَ الْعَظِيمِ ۝ وَبِجَاهِ نَبِيِّكَ الْكَرِيمِ وَبِالشُّهَدَاءِ الْبَدْرِيِّينَ وَبِسَائِرِ الصَّحَابَةِ أَجْمَعِينَ ۝ أَنْ تُكَفِّرَ عَنَّا الذُّنُوبَ ۝ وَتَسْتُرَ الْعُيُوبَ وَتُحَسِّنَ الْأَخْلَاقَ ۝ وَتُوَسِّعَ الْأَرْزَاقَ ۝ وَتَشْفِيَ الْأَسْقَامَ ۝ وَتُعَافِيَ الْآلَامَ ۝ وَأَنْ تَدْفَعَ عَنَّا وَعَنْ أَهْلِ بَلَدِنَا وَبَيْتِنَا هَذَا السُّمَّ النَّاقِعَ ۝ وَالدَّاءَ الْقَامِعَ ۝ وَالْوَبَاءَ الْقَاطِعَ ۝ إِنَّكَ مُجِيبٌ سَامِعٌ ۝ وَأَنْ تَصْرِفَ عَنَّا الطَّاعُونَ وَالْوَبَاءَ ۝ اَللَّهُمَّ نَوِّرْ بِالْعِلْمِ قُلُوبَنَا ۝ وَاسْتَعْمِلْ بِطَاعَتِكَ أَبْدَانَنَا ۝ وَخَلِّصْ مِنَ الْفِتَنِ أَسْرَارَنَا ۝ وَاشْغَلْ بِالْإِعْتِبَارِ أَفْكَارَنَا ۝ اَللَّهُمَّ اغْفِرْ لَنَا مَا سَلَفَ مِنْ ذُنُوبِنَا وَاعْصِمْنَا فِيمَا بَقِيَ مِنْ أَعْمَارِنَا ۝ اَللَّهُمَّ لَا تُؤَاخِذْنَا بِسُوءِ أَفْعَالِنَا وَلَا تُهْلِكْنَا بِخَطَايَانَا ۝ اَللَّهُمَّ إِنَّا نَسْأَلُكَ أَنْ تُعِيذَنَا مِنْ عَذَابِ الْقَبْرِ ۝ وَتُؤْمِنَنَا مِنَ الْفَزَعِ الْأَكْبَرِ ۝ وَتُنْجِيَنَا عَنْ دَارِ الْبَوَارِ ۝ وَتُسْكِنَنَا الْفِرْدَوْسَ مِنْ دَارِ الْقَرَارِ ۝ بِحَقِّ مُحَمَّدٍ وَآلِهِ الْأَبْرَارِ ۝ بِرَحْمَتِكَ يَا أَرْحَمَ الرَّاحِمِينَ ۝ وَالْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝ آمِينَ ۝',
    closingCalligraphyArabic: 'اَللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَآلِ مُحَمَّدٍ',
  );

  static String formatBadriyyeenPlainText() {
    final buf = StringBuffer()
      ..writeln(MajlisunnoorBaithCatalog.openingBasmalah)
      ..writeln();
    for (final line in MajlisunnoorBaithCatalog.tahlilBanner) {
      buf.writeln('${line.right}   —   ${line.left}');
    }
    buf.writeln();
    for (final stanza in MajlisunnoorBaithCatalog.stanzas) {
      buf.writeln(stanza.toPlainText());
      buf.writeln();
    }
    return buf.toString().trimRight();
  }

  static String formatFullPlainText() {
    final parts = <String>[
      bookletTitleArabic,
      openingFatiha.toPlainText(),
      openingIkhlas.toPlainText(),
      openingFalaq.toPlainText(),
      openingNas.toPlainText(),
      openingDua.toPlainText(),
      formatBadriyyeenPlainText(),
      preYaseenFatiha.toPlainText(),
      surahYaseen.toPlainText(),
      closingIkhlas.toPlainText(),
      closingFalaq.toPlainText(),
      closingNas.toPlainText(),
      closingDua.toPlainText(),
    ];
    return parts.join('\n\n────────────────────\n\n');
  }
}
