class MajlisBaithLine {
  final String right;
  final String left;

  const MajlisBaithLine({
    required this.right,
    required this.left,
  });
}

class MajlisBaithStanza {
  final String id;
  final int indexNumber;
  final List<MajlisBaithLine> lines;
  final bool isRed;
  final bool isArabiMalayalam;
  final bool hasTopRedDivider;

  const MajlisBaithStanza({
    required this.id,
    required this.indexNumber,
    required this.lines,
    this.isRed = false,
    this.isArabiMalayalam = false,
    this.hasTopRedDivider = false,
  });

  String toPlainText() => lines.map((l) => '${l.right}   —   ${l.left}').join('\n');
}

class MajlisunnoorBaithCatalog {
  MajlisunnoorBaithCatalog._();

  static const String openingBasmalah = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';

  /// Opening Kalima / Tahlil banner printed above the Badriyyeen Baith (Page 3).
  static const List<MajlisBaithLine> tahlilBanner = [
    MajlisBaithLine(
      right: 'لَا إِلَٰهَ إِلَّا اللَّهُ',
      left: 'لَا إِلَٰهَ إِلَّا اللَّهُ',
    ),
    MajlisBaithLine(
      right: 'لَا إِلَٰهَ إِلَّا اللَّهُ',
      left: 'مُحَمَّدٌ رَّسُولُ اللَّهِ',
    ),
  ];

  /// Complete Badriyyeen Baith (Pages 3–13) in exact sequence,
  /// preserving split-word hemistich continuations, red refrains, and Arabi-Malayalam stanzas.
  static const List<MajlisBaithStanza> stanzas = [
    // Page 3
    MajlisBaithStanza(
      id: 'baith_1',
      indexNumber: 1,
      lines: [
        MajlisBaithLine(right: 'أَبْدَأُ بِسْمِ الْوَاحِدِ', left: 'حَمْداً لَهُ بِالْآبِدِ'),
        MajlisBaithLine(right: 'صَلِّي عَلَى مُحَمَّدٍ', left: 'وَالْآلِ وَسَلَامُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_2',
      indexNumber: 2,
      lines: [
        MajlisBaithLine(right: 'أَدْعُوكَ يَا مَوْلَى لَنَا', left: 'بِأَهْلِ بَدْرٍ بَدْرُنَا'),
        MajlisBaithLine(right: 'مُحَمَّدٌ نَبِيُّنَا', left: 'صَلَّ عَلَيْهِ يَا اَللَّهُ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_3',
      indexNumber: 3,
      lines: [
        MajlisBaithLine(right: 'أَبُوبَكْرٍ عُمَرُ', left: 'عُثْمَانُ ثُمَّ حَيْدَرُ'),
        MajlisBaithLine(right: 'نَسْلٌ لِعَوْفٍ عَامِرُ', left: 'وَطَلْحَةُ بْنُ عُبَيْدِ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_4',
      indexNumber: 4,
      lines: [
        MajlisBaithLine(right: 'أَلِفاً زُبَيْرٌ يُبْرِئُ', left: 'سَعْدٌ سَعِيدٌ هَانِئُ'),
        MajlisBaithLine(right: 'أَسْعَدُ عِمْرَانٌ وَأُ', left: 'بَيٌّ أَبِي عَبْدُ اللَّهِ'),
      ],
    ),
    // Page 4
    MajlisBaithStanza(
      id: 'baith_5',
      indexNumber: 5,
      lines: [
        MajlisBaithLine(right: 'أَوْسٌ أَبُو الْمَخْشِي وَأُ', left: 'نَيْسٌ إِيَاسٌ يَصْدَأُ'),
        MajlisBaithLine(right: 'أَوْسٌ أَبُو شَيْخٍ وَأُ', left: 'سَيْدٌ وَسَعْدٌ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_6',
      indexNumber: 6,
      lines: [
        MajlisBaithLine(right: 'بِشْرٌ خُبَيْبٌ سَائِبُ', left: 'عَمْرٌو عُبَيْدٌ حَاطِبُ'),
        MajlisBaithLine(right: 'بُجَيْرٌ وَهْبٌ سَائِبُ', left: 'أَبُو حَبِيبٍ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_7',
      indexNumber: 7,
      lines: [
        MajlisBaithLine(right: 'بَرَاءُ خَبَّابٌ أَبُو', left: 'حَبَّةَ وَسَعْدٌ مُصْعَبُ'),
        MajlisBaithLine(right: 'بَحَّاثُهُمْ وَمُعَتِّبُ', left: 'أَبُو لُبَابَةَ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_8',
      indexNumber: 8,
      lines: [
        MajlisBaithLine(right: 'تَمِيمُهُمْ وَمُرَارَةُ', left: 'أَبُو قَتَادَةَ عُتْبَةُ'),
        MajlisBaithLine(right: 'تَمِيمُنَا وَعُمَارَةُ', left: 'وَعُتْبَةُ بْنُ عَبْدِ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_9',
      indexNumber: 9,
      lines: [
        MajlisBaithLine(right: 'تَمِيمُهُمْ وَعُبَادَةُ', left: 'وَمُعَتِّبٌ عُكَّاشَةُ'),
        MajlisBaithLine(right: 'تَاجاً قَتَادَةُ عُقْبَةُ', left: 'أَبٌ لِصِرْمَةَ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_10',
      indexNumber: 10,
      lines: [
        MajlisBaithLine(right: 'ثَعْلَبَةٌ وَالْحَارِثُ', left: 'وَثَابِتٌ وَالْحَارِثُ'),
        MajlisBaithLine(right: 'ثَقْفٌ عُمَيْرٌ حَارِثُ', left: 'أَبٌ لِهَيْثَمَ عَبْدُ اللَّهِ'),
      ],
    ),
    // Page 5
    MajlisBaithStanza(
      id: 'baith_11',
      indexNumber: 11,
      isRed: true,
      lines: [
        MajlisBaithLine(right: 'صَلَّى وَسَلَّمَ رَبُّنَا', left: 'عَلَى الرَّسُولِ نَبِيِّنَا'),
        MajlisBaithLine(right: 'مُحَمَّدٍ حَبِيبِنَا', left: 'فَكُنْ لَنَا يَا رَبَّنَا'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_12',
      indexNumber: 12,
      lines: [
        MajlisBaithLine(right: 'ثَعْلَبَةٌ وَالْحَارِثُ', left: 'حَارِثَةٌ وَالْحَارِثُ'),
        MajlisBaithLine(right: 'ثَابِتُهُمْ وَالْحَارِثُ', left: 'أَبٌ لِمَرْثَدْ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_13',
      indexNumber: 13,
      lines: [
        MajlisBaithLine(right: 'جَبْرٌ وَمِدْلَاجٌ وَجُـ', left: 'ـبَيْرُ عُمَيْرٌ يُفْرِجُ'),
        MajlisBaithLine(right: 'جَبَّارُهُمْ عَمْرٌو نُجُوا', left: 'سَعْدٌ عُبَيْدٌ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_14',
      indexNumber: 14,
      lines: [
        MajlisBaithLine(right: 'جَابِرُهُمْ سَعْدٌ رُجُوا', left: 'أَبُو دُجَانَةَ ارْتَجُوا'),
        MajlisBaithLine(right: 'جُوداً حَرَامٌ فَرَّجُوا', left: 'شَرِيعَةَ بْنِ عَبْدِ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_15',
      indexNumber: 15,
      lines: [
        MajlisBaithLine(right: 'حَمْزَةُ حَارِثٌ وَحُـ', left: 'ـبَابُ حَبِيبٌ مِسْطَحُ'),
        MajlisBaithLine(right: 'حَاطِبُنَا الثَّابِتُ حُـ', left: 'ـصَيْنُ سُهَيْلٌ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_16',
      indexNumber: 16,
      lines: [
        MajlisBaithLine(right: 'حَمْزَةُ حَارِثٌ وَحُـ', left: 'ـرَيْثٌ وَحَارِثٌ دُحُوا'),
        MajlisBaithLine(right: 'حَارِثُهُمْ عَمْرٌو صُحُوا', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    // Page 6
    MajlisBaithStanza(
      id: 'baith_17',
      indexNumber: 17,
      lines: [
        MajlisBaithLine(right: 'خَلَّادٌ خَالِدٌ وَخُـ', left: 'ـبَيْبُ صُبَيْحُهُمْ أَخُو'),
        MajlisBaithLine(right: 'خَلَّادُنَا عَمْرٌو وَخُـ', left: 'ـرَيْمٌ سُلَيْمٌ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_18',
      indexNumber: 18,
      lines: [
        MajlisBaithLine(right: 'خَوَّاتُ خَارِجَةٌ وَخُـ', left: 'ـلَيْدٌ خَلِيفَةٌ سُخُوا'),
        MajlisBaithLine(right: 'خَبَّابُ خَارِجَةٌ رُخُوا', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_19',
      indexNumber: 19,
      lines: [
        MajlisBaithLine(right: 'دُرَّى عُبَيْدٌ مَعْبَدُ', left: 'زَيْدٌ زِيَادٌ مَرْثَدُ'),
        MajlisBaithLine(right: 'دُكَيْنُ سَعْدٌ خَالِدُ', left: 'أَبُو خُزَيْمَةَ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_20',
      indexNumber: 20,
      lines: [
        MajlisBaithLine(right: 'دَاءُ الْعُصَاةِ مُحَمَّدُ', left: 'سَعْدٌ يَزِيدُ الْمَعْبَدُ'),
        MajlisBaithLine(right: 'دُرَّى خُنَيْسٌ رَاشِدُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_21',
      indexNumber: 21,
      lines: [
        MajlisBaithLine(right: 'ذَكْوَانُنَا وَمُعَوِّذُ', left: 'وَمُجَذَّرٌ وَمُعَوِّذُ'),
        MajlisBaithLine(right: 'ذَهَبِي مُعَاذٌ عَائِذُ', left: 'أَبُو حُذَيْفَةَ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_22',
      indexNumber: 22,
      isRed: true,
      lines: [
        MajlisBaithLine(right: 'رِضْوَانُ رَبِّي عَنْكُمُ', left: 'يَا أَهْلَ بَدْرٍ مِنْكُمُ'),
        MajlisBaithLine(right: 'نَرْجُوا نَجَاةً نُكْرَمُ', left: 'كُونُوا لَنَا يَاهُودَنَا'),
      ],
    ),
    // Page 7
    MajlisBaithStanza(
      id: 'baith_23',
      indexNumber: 23,
      lines: [
        MajlisBaithLine(right: 'ذُخْرِي وَمَسْعُودٌ وَذُو', left: 'عِلْمٍ يَزِيدُ اللَّائِذُ'),
        MajlisBaithLine(right: 'ذَنْباً عُبَيْدٌ يُنْقِذُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_24',
      indexNumber: 24,
      lines: [
        MajlisBaithLine(right: 'رَبِيعُنَا وَالْعَامِرُ', left: 'عَامِرُ عُمَيْرٌ مَعْمَرُ'),
        MajlisBaithLine(right: 'رَافِعُهُمْ وَالْمُنْذِرُ', left: 'أَبٌ لِمُنْذِرْ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_25',
      indexNumber: 25,
      lines: [
        MajlisBaithLine(right: 'رُخَيْلَةٌ وَمُحَرَّرُ', left: 'وَرِفَاعَةٌ وَالْمُظْهِرُ'),
        MajlisBaithLine(right: 'رَبِيعَةٌ وَالْمُنْذِرُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_26',
      indexNumber: 26,
      lines: [
        MajlisBaithLine(right: 'زَيْدٌ زِيَادٌ مُحْرِزُ', left: 'حَارِثٌ وَمَسْعُودٌ جُزُوا'),
        MajlisBaithLine(right: 'زَيْدٌ أَبُو قَيْسٍ غُزُوا', left: 'زَيْدٌ مُعَاذٌ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_27',
      indexNumber: 27,
      lines: [
        MajlisBaithLine(right: 'زَيْدٌ أَبُو دَاوُدَ زُ', left: 'هُوداً زِيَادٌ يُبْرِزُ'),
        MajlisBaithLine(right: 'زَيْدٌ يَزِيدُ الْمُحْرِزُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_28',
      indexNumber: 28,
      lines: [
        MajlisBaithLine(right: 'سَهْلٌ بَشِيرٌ ثُمَّ سُـ', left: 'ـبَيْعُ سُلَيْمٌ أَنَسُ'),
        MajlisBaithLine(right: 'سَعْدٌ أَبُو الْيَسْرِ وَسُـ', left: 'ـهَيْلٌ سُلَيْمٌ عَبْدُ اللَّهِ'),
      ],
    ),
    // Page 8
    MajlisBaithStanza(
      id: 'baith_29',
      indexNumber: 29,
      lines: [
        MajlisBaithLine(right: 'سَعْدٌ إِيَاسٌ أَخْنَسُ', left: 'عَبْسٌ وَسَلَمَةُ بَسْبَسُ'),
        MajlisBaithLine(right: 'سَهْلٌ وَأَوْسُ الْفَارِسُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_30',
      indexNumber: 30,
      lines: [
        MajlisBaithLine(right: 'شَرِيكُنَا الْخِرَاشُ شَا', left: 'وَذُو الشِّمَالَيْنِ الْخِشَا'),
        MajlisBaithLine(right: 'شَمَّاسُ خِدَاشٌ يُشَا', left: 'عَامِرٌ شُجَاعٌ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_31',
      indexNumber: 31,
      lines: [
        MajlisBaithLine(right: 'شَمْسِي أَبُو كَبْشَةَ فَشَا', left: 'يَزِيدُ خَلَّادٌ نَشَا'),
        MajlisBaithLine(right: 'شَاهِي أَبُو سَبْرَةَ مَشَا', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_32',
      indexNumber: 32,
      lines: [
        MajlisBaithLine(right: 'صَفْوَانُ عَبَّادٌ وَصُـ', left: 'ـهَيْبٌ أَبُو حَسَنٍ خُصُوا'),
        MajlisBaithLine(right: 'صاًّ سَائِبٌ يَزِيدُ صُـ', left: 'ـبَيْحٌ سَلَامَةُ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_33',
      indexNumber: 33,
      isRed: true,
      isArabiMalayalam: true,
      lines: [
        MajlisBaithLine(right: 'يَلَّا بَلَالُمْ آفَتُّمْ', left: 'أَدْبَغِيرُكَضْ مُصِيبَتُّمْ'),
        MajlisBaithLine(right: 'بَدْرِيغَّضْ بَرَكَتَّنَالْ', left: 'أُمَّيِ كَاكَّنَمْ يَا رَبَّنَا'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_34',
      indexNumber: 34,
      lines: [
        MajlisBaithLine(right: 'صَافٍ أَبُو الْأَعْوَرِ صُـ', left: 'ـيُوداً عَدِيٌّ يُخْلِصُ'),
        MajlisBaithLine(right: 'صَيْفِيُّهُمُ الْمُحْرِصُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    // Page 9
    MajlisBaithStanza(
      id: 'baith_35',
      indexNumber: 35,
      lines: [
        MajlisBaithLine(right: 'ضَحَّاكُهُمْ عَمْرٌو رِضَا', left: 'نَضْرٌ عِيَاضٌ عَارِضَا'),
        MajlisBaithLine(right: 'ضَحَّاكُ عَامِرٌ رِضَا', left: 'وَجَابِرُ بْنُ عَبْدِ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_36',
      indexNumber: 36,
      lines: [
        MajlisBaithLine(right: 'ضَمْرَةُ رِبْعِيٌّ يُضَا', left: 'وَأَبٌ لِضَيَّاحٍ قَضَا'),
        MajlisBaithLine(right: 'ضَرْباً أَبُو حَنَّةَ مَضَى', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_37',
      indexNumber: 37,
      lines: [
        MajlisBaithLine(right: 'طُفَيْلُ رَافِعٌ وَطُـ', left: 'ـفَيْلُ لَنَا وَسُوَيْبِطُ'),
        MajlisBaithLine(right: 'طُلَيْبُهُمْ سَهْلٌ وَطُـ', left: 'ـفَيْلُ سَلِيطٌ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_38',
      indexNumber: 38,
      lines: [
        MajlisBaithLine(right: 'طُرًّا وَحَارِثَةٌ بِطُـ', left: 'ـهُورِ عَطِيَّةٌ خُطُوا'),
        MajlisBaithLine(right: 'طَعْناً عُمَيْرٌ يُسْخِطُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_39',
      indexNumber: 39,
      lines: [
        MajlisBaithLine(right: 'ظُهَيْرُ حَارِثَةٌ تَظَا', left: 'هَرَ عَامِرٌ مُنْذِرْ لَظَا'),
        MajlisBaithLine(right: 'ظَهْراً مُعَاذٌ حَافِظَا', left: 'أَبُو سَلِيطٍ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_40',
      indexNumber: 40,
      lines: [
        MajlisBaithLine(right: 'ظِلِّي أَبُو أَيُّوبَ ظَا', left: 'هَرَ عَامِرْ عَاصِمْ لَظَا'),
        MajlisBaithLine(right: 'ظَنًّا عُمَيْرٌ وَاعِظَا', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    // Page 10
    MajlisBaithStanza(
      id: 'baith_41',
      indexNumber: 41,
      lines: [
        MajlisBaithLine(right: 'عُقْبَةُ عَمْرٌو رَافِعُ', left: 'عَبْدَةُ سَعْدٌ مِهْجَعُ'),
        MajlisBaithLine(right: 'عُبَادَةُ وَالرَّافِعُ', left: 'أَبٌ لِمَسْعُودْ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_42',
      indexNumber: 42,
      lines: [
        MajlisBaithLine(right: 'عُقْبَةُ عَبَّادٌ وَعُـ', left: 'ـصَيْمَةُ عَمَّارٌ سُعُوا'),
        MajlisBaithLine(right: 'عُتْبَةُ عَامِرٌ دُعُوا', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_43',
      indexNumber: 43,
      lines: [
        MajlisBaithLine(right: 'غَنَّامُ خَلَّادٌ وَغَا', left: 'نُعْمَانُ سَعْدٌ مُصْبِغاً'),
        MajlisBaithLine(right: 'غَزْواً مُغِيثٌ سَابِغاً', left: 'أَبٌ لِسَلَمَةَ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_44',
      indexNumber: 44,
      isRed: true,
      isArabiMalayalam: true,
      lines: [
        MajlisBaithLine(right: 'دَبَّمْ وَبَاوَسُورِيُمْ', left: 'مَرُّضَّ دِينَمْ اَدَنكَلُمْ'),
        MajlisBaithLine(right: 'بَدْرِينْكَضْ بَرَكَتَّنَالْ', left: 'شِفَيَاكَّنَمْ يَا رَبَّنَا'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_45',
      indexNumber: 45,
      lines: [
        MajlisBaithLine(right: 'غَزًّا وَسَبْرَةٌ وَغَا', left: 'لِينَا وَوَدَقَةُ ابْتَغَا'),
        MajlisBaithLine(right: 'غَيْظاً وَثَابِتٌ وَغَا', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_46',
      indexNumber: 46,
      lines: [
        MajlisBaithLine(right: 'فَرْوَةُ رَافِعٌ رِفَا', left: 'عَتُنَا أَبُو سِنَانَ فَا'),
        MajlisBaithLine(right: 'فَاكِهُنَا عَوْفٌ صَفَا', left: 'سَعْدٌ وَحَارِثْ عَبْدُ اللَّهِ'),
      ],
    ),
    // Page 11
    MajlisBaithStanza(
      id: 'baith_47',
      indexNumber: 47,
      lines: [
        MajlisBaithLine(right: 'فَيَزِيدُ أَنَسَةٌ رِفَا', left: 'عَتُهُمْ عُبَادَةٌ وَفَا'),
        MajlisBaithLine(right: 'فَالْحَارِثَةُ الْمُصْطَفَى', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_48',
      indexNumber: 48,
      lines: [
        MajlisBaithLine(right: 'قُطْبَةُ مِقْدَادٌ وَقُـ', left: 'ـدَامَةُ خَوْلِيٌّ نُقُوا'),
        MajlisBaithLine(right: 'قَيْسٌ وَمَسْعُودٌ رُقُوا', left: 'قَيْسٌ سُرَاقَةُ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_49',
      indexNumber: 49,
      lines: [
        MajlisBaithLine(right: 'قَيْسٌ سُرَاقَةُ سُقُوا', left: 'عُقْبَةُ عِصْمَةٌ بُقُوا'),
        MajlisBaithLine(right: 'قَيْسٌ مُعَتِّبٌ وُقُوا', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_50',
      indexNumber: 50,
      lines: [
        MajlisBaithLine(right: 'كَعْبٌ سِمَاكٌ مَالِكُ', left: 'مَسْعُودٌ عَمْرٌو مَالِكُ'),
        MajlisBaithLine(right: 'كَعْبٌ مُعَاذٌ مَالِكُ', left: 'أَبٌ لِخَالِدْ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_51',
      indexNumber: 51,
      lines: [
        MajlisBaithLine(right: 'كَعْبٌ رِفَاعَةُ مَالِكُ', left: 'عَمْرٌو وَسَلَمَةُ مَالِكُ'),
        MajlisBaithLine(right: 'كَذَا عُمَارَةُ مَالِكُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_52',
      indexNumber: 52,
      lines: [
        MajlisBaithLine(right: 'لِبْذَةُ سَهْلٌ مَعْقِلُ', left: 'سَهْلٌ بِلَالٌ عَاقِلُ'),
        MajlisBaithLine(right: 'لِيناً عُوَيْمٌ نَوْفَلُ', left: 'هَذَا نَسِيلُ عَبْدِ اللَّهِ'),
      ],
    ),
    // Page 12
    MajlisBaithStanza(
      id: 'baith_53',
      indexNumber: 53,
      lines: [
        MajlisBaithLine(right: 'لَمْعاً وَمَالِكٌ أُولُوا', left: 'أَبُو عَقِيلٍ يَعْمَلُ'),
        MajlisBaithLine(right: 'لَيْلاً مُلَيْلُ يَعْدِلُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_54',
      indexNumber: 54,
      lines: [
        MajlisBaithLine(right: 'مَعْنٌ سُلَيْمٌ سَالِمُ', left: 'عَمْرٌو عُمَيْرٌ أَرْقَمُ'),
        MajlisBaithLine(right: 'مُبَشِّرٌ وَالْعَاصِمُ', left: 'أَبُو مُلَيْلٍ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_55',
      indexNumber: 55,
      isRed: true,
      isArabiMalayalam: true,
      lines: [
        MajlisBaithLine(right: 'دَاهَمْ مَوْتَدْ كُودَّدُمْ', left: 'إِبْلِيسْ كُوزِنَ كَادَّدُمْ'),
        MajlisBaithLine(right: 'نَيَرَمْ لَعِينْ أَوَنَ ادُوَانْ', left: 'بَدْرِيغْضَالْ تُبَ رَبَّنَا'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_56',
      indexNumber: 56,
      lines: [
        MajlisBaithLine(right: 'مَسْعُودُهُمْ وَالْعَاصِمُ', left: 'أَبٌ لِحَمْزَةَ سَالِمُ'),
        MajlisBaithLine(right: 'مَالِكُنَا وَالْعَاصِمُ', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_57',
      indexNumber: 57,
      lines: [
        MajlisBaithLine(right: 'نُعْمَانُ سُفْيَانٌ لَنَا', left: 'نُعْمَانُ عَجْلَانٌ سِنَا'),
        MajlisBaithLine(right: 'نُهُمُ النُّعَيْمَانُ سَنَا', left: 'نُعْمَانُ مَعْنٌ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_58',
      indexNumber: 58,
      lines: [
        MajlisBaithLine(right: 'نُعْمَانُ ثَعْلَبَةٌ سِنَا', left: 'نُ الْعَمْرِو عَنْتَرَةُ لَنَا'),
        MajlisBaithLine(right: 'نُعْمَانُ عِتْبَانٌ لَنَا', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    // Page 12 bottom -> Page 13 top
    MajlisBaithStanza(
      id: 'baith_59',
      indexNumber: 59,
      lines: [
        MajlisBaithLine(right: 'وَهْبٌ وَعَبَّادٌ سَوَا', left: 'دُ عَبْدُ رَحْمَنٍ دَوَا'),
        MajlisBaithLine(right: 'وَالْعَاصِمُ الْعَامِرُ وَا', left: 'قِدُنَا وَزَيْدٌ عَبْدُ اللَّهِ'),
      ],
    ),
    // Page 13
    MajlisBaithStanza(
      id: 'baith_60',
      indexNumber: 60,
      lines: [
        MajlisBaithLine(right: 'وَأَبٌ لِخَارِجَةٍ سَوَا', left: 'دُ ثَابِتٌ نُعْمَنُ وَا'),
        MajlisBaithLine(right: 'وَدِيعَةُ الْمَسْعُودُ وَا', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_61',
      indexNumber: 61,
      lines: [
        MajlisBaithLine(right: 'هُبَيْلُ عُثْمَانٌ وَهِـ', left: 'ـلَالُ وَعَبْدُ رَبِّهِ'),
        MajlisBaithLine(right: 'هُوداً عُبَيْدٌ ثُمَّ هِـ', left: 'ـلَالُ مُعَاذٌ عَبْدُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_62',
      indexNumber: 62,
      lines: [
        MajlisBaithLine(right: 'هَادٍ أَبُو طَلْحَةَ هِـ', left: 'ـبَاتاً وَثَابِتٌ بَهِي'),
        MajlisBaithLine(right: 'هَذَا تَمَامُ مُنْتَهِي', left: 'عَنْ كُلِّهِمْ رِضْوَانُ اللَّهِ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_63',
      indexNumber: 63,
      lines: [
        MajlisBaithLine(right: 'لَا رَبَّ سِوَاكَ عَلَا', left: 'مِنْ كُلِّ آفَاتٍ بَلَا'),
        MajlisBaithLine(right: 'لَاتٍ مُصِيبَاتٍ غَلَا', left: 'أَنْ تَحْمِيَنِّي يَا اَللَّهُ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_64',
      indexNumber: 64,
      lines: [
        MajlisBaithLine(right: 'يَسِّرْ سَكَرَاتٍ لِيَا', left: 'تُمِيتُ دِينَ الْمُنْجِيَا'),
        MajlisBaithLine(right: 'يَا مَنْ بَقِي عَنْ هَاوِيَا', left: 'قِنِي دَوَاماً يَا اَللَّهُ'),
      ],
    ),
    MajlisBaithStanza(
      id: 'baith_65',
      indexNumber: 65,
      hasTopRedDivider: true,
      lines: [
        MajlisBaithLine(right: 'يَا مَنْ دُعِي نِظَامِيَا', left: 'سِتِّينَ تَمَّتْ صَلِّيَا'),
        MajlisBaithLine(right: 'يَوْماً دُجاً لِلْمُنْجِيَا', left: 'آمِينَ سَلِّمْ يَا اَللَّهُ'),
      ],
    ),
  ];
}
