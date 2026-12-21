/// Offline structured booklet catalog for **Inside Salah**, **After Salah Adhkar**,
/// **General / Common Dua**, and the **5 Daily Prayer Duas** (Subh, Dhuhr, Asr,
/// Maghrib, Isha), transcribed faithfully from the traditional SKSSF Cyberwing
/// prayer liturgy booklet.
///
/// The clause pause marker `'۝'` is rendered consistently as a custom scalloped
/// Islamic medallion (`OrnateDuaPauseBadge` in UI, `MeasuredPdfParagraph.fromDuaMarkerText`
/// in PDF exports) and stripped/replaced cleanly in plain-text sharing.
library;

enum PrayerDuaSection {
  insideSalah,
  afterSalah,
  generalDua,
  fivePrayers,
}

enum DailyPrayerSlot {
  subh,
  dhuhr,
  asr,
  maghrib,
  isha,
}

class PrayerDuaItem {
  final String id;
  final PrayerDuaSection section;
  final DailyPrayerSlot? prayerSlot;
  final String titleEn;
  final String titleMl;
  final String titleAr;
  final String arabic;
  final String translationEn;
  final String translationMl;
  final String reference;
  final int targetCount;
  final bool hasSharedOpening;
  final bool hasSharedClosing;

  const PrayerDuaItem({
    required this.id,
    required this.section,
    this.prayerSlot,
    required this.titleEn,
    required this.titleMl,
    required this.titleAr,
    required this.arabic,
    required this.translationEn,
    required this.translationMl,
    this.reference = '',
    this.targetCount = 1,
    this.hasSharedOpening = false,
    this.hasSharedClosing = false,
  });

  String titleFor(String lang) {
    if (lang == 'ml') return titleMl;
    if (lang == 'ar') return titleAr;
    return titleEn;
  }

  String meaningFor(String lang) {
    if (lang == 'ml') return translationMl;
    return translationEn;
  }

  bool get supportsSharedParts => hasSharedOpening || hasSharedClosing;

  String fullArabic({required bool includeCommon}) {
    final parts = <String>[];
    if (includeCommon && hasSharedOpening) {
      parts.add(PrayerDuasCatalog.commonOpeningArabic);
    }
    parts.add(arabic);
    if (includeCommon && hasSharedClosing) {
      parts.add(PrayerDuasCatalog.commonClosingArabic);
    }
    return parts.join(' ');
  }

  String fullMeaningFor(String lang, {required bool includeCommon}) {
    final parts = <String>[];
    if (includeCommon && hasSharedOpening) {
      parts.add(
        lang == 'ml'
            ? PrayerDuasCatalog.commonOpeningMl
            : PrayerDuasCatalog.commonOpeningEn,
      );
    }
    parts.add(meaningFor(lang));
    if (includeCommon && hasSharedClosing) {
      parts.add(
        lang == 'ml'
            ? PrayerDuasCatalog.commonClosingMl
            : PrayerDuasCatalog.commonClosingEn,
      );
    }
    return parts.join('\n\n');
  }

  /// Plain text suitable for clipboard/WhatsApp sharing.
  String toPlainText({
    required String lang,
    required bool includeCommon,
    required bool includeMeaning,
  }) {
    final buf = StringBuffer();
    buf.writeln(titleFor(lang));
    if (titleAr != titleFor(lang)) {
      buf.writeln(titleAr);
    }
    if (targetCount > 1) {
      buf.writeln('(${targetCount}×)');
    }
    buf.writeln();
    buf.writeln(PrayerDuasCatalog.toPlainArabic(
      fullArabic(includeCommon: includeCommon),
    ));
    if (includeMeaning && lang != 'ar') {
      final meaning = fullMeaningFor(lang, includeCommon: includeCommon).trim();
      if (meaning.isNotEmpty) {
        buf.writeln();
        buf.writeln(meaning);
      }
    }
    if (reference.isNotEmpty) {
      buf.writeln();
      buf.writeln('— $reference');
    }
    return buf.toString().trim();
  }
}

class PrayerDuasCatalog {
  PrayerDuasCatalog._();

  static const String bookletTitleAr = 'الأَذْكَارُ وَالدُّعَاءُ بَعْدَ الصَّلَاةِ';
  static const String bookletTitleEn = 'Prayers & Duas (Inside & After 5 Salah)';
  static const String bookletTitleMl = 'നിസ്കാരത്തിലും ശേഷവുമുള്ള ദിക്റുകളും ദുആകളും';

  static String toPlainArabic(String text) {
    return text
        .replaceAll('۝', '•')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String toArabicDigits(int value) {
    const western = '0123456789';
    const arabic = '٠١٢٣٤٥٦٧٨٩';
    final s = value.toString();
    final out = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final idx = western.indexOf(s[i]);
      out.write(idx >= 0 ? arabic[idx] : s[i]);
    }
    return out.toString();
  }

  // ===========================================================================
  // SHARED CANONICAL OPENING & CLOSING (Repeated in all 5 daily prayer duas)
  // ===========================================================================

  static const String commonOpeningTitleEn = 'Common Opening (Shared in All 5 Prayers)';
  static const String commonOpeningTitleMl = 'പൊതുവായ തുടക്കം (5 നേരത്തും ആവർത്തിക്കുന്നത്)';
  static const String commonOpeningTitleAr = 'مُقَدِّمَةُ الدُّعَاءِ الْمُشْتَرَكَةُ';

  static const String commonOpeningArabic =
      'الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝ اللَّهُمَّ صَلِّ عَلَى سَيِّدِنَا مُحَمَّدٍ وَعَلَى آلِ سَيِّدِنَا مُحَمَّدٍ ۝ اللَّهُمَّ اغْفِرْ لَنَا ذُنُوبَنَا وَخَطَايَانَا كُلَّهَا ۝ اللَّهُمَّ أَنْعِشْنَا وَاجْبُرْنَا وَاهْدِنَا لِصَالِحِ الْأَعْمَالِ وَالْأَخْلَاقِ ۝ إِنَّهُ لَا يَهْدِي لِصَالِحِهَا وَلَا يَصْرِفُ سَيِّئَهَا إِلَّا أَنْتَ تَوَفَّنَا مُسْلِمِينَ وَالْحِقْنَا بِالصَّالِحِينَ ۝';

  static const String commonOpeningEn =
      'All praise is due to Allah, Lord of the worlds. O Allah, send blessings upon our master Muhammad and upon the family of our master Muhammad. O Allah, forgive us all our sins and mistakes. O Allah, uplift us, mend our shortcomings, and guide us to righteous deeds and noble character; indeed, none guides to what is righteous nor turns away what is evil except You. Cause us to die as Muslims and join us with the righteous.';

  static const String commonOpeningMl =
      'ലോകരക്ഷിതാവായ അല്ലാഹുവിനാണ് സർവ്വസ്തുതിയും. അല്ലാഹുവേ, ഞങ്ങളുടെ നേതാവായ മുഹമ്മദ് നബി(സ)ക്കും അവിടുത്തെ കുടുംബത്തിനും നീ സ്വലാത്ത് വർഷിക്കേണമേ. അല്ലാഹുവേ, ഞങ്ങളുടെ എല്ലാ പാപങ്ങളും തെറ്റുകളും ഞങ്ങൾക്ക് പൊറുത്തുതരേണമേ. അല്ലാഹുവേ, ഞങ്ങളെ ഉണർത്തുകയും കുറവുകൾ പരിഹരിക്കുകയും സൽകർമ്മങ്ങളിലേക്കും ഉത്തമ സ്വഭാവങ്ങളിലേക്കും ഞങ്ങളെ നയിക്കുകയും ചെയ്യേണമേ. നന്മയിലേയ്ക്ക് നയിക്കുവാനോ തിന്മയെ തടയുവാനോ നീയല്ലാതെ മറ്റാരുമില്ല. ഞങ്ങളെ മുസ്‌ലിംകളായി മരിപ്പിക്കുകയും സജ്ജനങ്ങളോടൊപ്പം ചേർക്കുകയും ചെയ്യേണമേ.';

  static const String commonClosingTitleEn = 'Common Closing (Shared in All 5 Prayers)';
  static const String commonClosingTitleMl = 'പൊതുവായ അവസാനം (5 നേരത്തും ആവർത്തിക്കുന്നത്)';
  static const String commonClosingTitleAr = 'خَاتِمَةُ الدُّعَاءِ الْمُشْتَرَكَةُ';

  static const String commonClosingArabic =
      'اللَّهُمَّ اغْفِرْ لَنَا وَارْحَمْنَا وَلِوَالِدَيْنَا وَلِمَشَائِخِنَا وَلِأَسَاتِيذِنَا وَلِأَصْحَابِنَا وَلِأَحْبَابِنَا وَلِجِيرَانِنَا وَلِمَنْ أَحَبَّ وَأَحْسَنَ إِلَيْنَا وَلِمَنْ لَهُ حَقٌّ عَلَيْنَا وَلِجَمِيعِ أُمَّةِ سَيِّدِنَا مُحَمَّدٍ ﷺ ۝ وَقِنَا شَرَّ مَا قَضَيْتَ ۝ اللَّهُمَّ احْفَظْنَا يَا فَيَّاضُ ۝ مِنْ جَمِيعِ الْبَلَايَا وَالْأَعْدَاءِ وَالْأَمْرَاضِ ۝ رَبَّنَا تَقَبَّلْ مِنَّا إِنَّكَ أَنْتَ السَّمِيعُ الْعَلِيمُ ۝ وَتُبْ عَلَيْنَا إِنَّكَ أَنْتَ التَّوَّابُ الرَّحِيمُ ۝ بِرَحْمَتِكَ يَا أَرْحَمَ الرَّاحِمِينَ ۝';

  static const String commonClosingEn =
      'O Allah, forgive us and have mercy on us, and on our parents, our spiritual guides (mashaikh), our teachers, our companions, our loved ones, our neighbors, those who love and show kindness to us, those who hold a right over us, and the entire Ummah of our master Muhammad (peace and blessings be upon him). Protect us from the evil of what You have decreed. O Allah, O Most Bountiful (Ya Fayyad), safeguard us from all calamities, enemies, and illnesses. Our Lord, accept from us; indeed You are the All-Hearing, the All-Knowing. And accept our repentance; indeed You are the Accepting of repentance, the Most Merciful. By Your mercy, O Most Merciful of the merciful.';

  static const String commonClosingMl =
      'അല്ലാഹുവേ, ഞങ്ങൾക്കും ഞങ്ങളുടെ മാതാപിതാക്കൾക്കും, മശാഇഖുമാർക്കും, ഉസ്താദുമാർക്കും, കൂട്ടുകാർക്കും, സ്നേഹിക്കുന്നവർക്കും, അയൽവാസികൾക്കും, ഞങ്ങളോട് നന്മയും സ്നേഹവും കാണിച്ചവർക്കും, ഞങ്ങളുടെ മേൽ അവകാശമുള്ളവർക്കും, മുഹമ്മദ് നബി(സ)യുടെ മുഴുവൻ ഉമ്മത്തിനും നീ പൊറുത്തുതരികയും കരുണ ചെയ്യുകയും ചെയ്യേണമേ. നീ വിധിച്ച കാര്യങ്ങളുടെ തിന്മയിൽ നിന്ന് ഞങ്ങളെ കാക്കേണമേ. അല്ലാഹുവേ, അത്യുദാരനായ നാഥാ, എല്ലാ വിപത്തുകളിൽ നിന്നും ശത്രുക്കളിൽ നിന്നും രോഗങ്ങളിൽ നിന്നും ഞങ്ങളെ നീ സംരക്ഷിക്കേണമേ. ഞങ്ങളുടെ നാഥാ, ഞങ്ങളിൽ നിന്ന് നീ സ്വീകരിക്കേണമേ; തീർച്ചയായും നീ എല്ലാം കേൾക്കുന്നവനും അറിയുന്നവനുമാണ്. ഞങ്ങളുടെ തൗബ നീ സ്വീകരിക്കേണമേ; തീർച്ചയായും നീ പശ്ചാത്താപം സ്വീകരിക്കുന്നവനും പരമകാരുണികനുമാണ്. കരുണ ചെയ്യുന്നവരിൽ വെച്ച് ഏറ്റവും വലിയ കരുണാനിധിയായ നിന്റെ കരുണയാൽ സ്വീകരിക്കേണമേ.';

  // ===========================================================================
  // 1. INSIDE SALAH (നിസ്കാരത്തിൽ ഉള്ളത്)
  // ===========================================================================

  static const List<PrayerDuaItem> insideSalahItems = [
    PrayerDuaItem(
      id: 'inside_salah_wajjahtu',
      section: PrayerDuaSection.insideSalah,
      titleEn: 'Opening Supplication (Wajjahtu)',
      titleMl: 'പ്രാരംഭപ്രാർത്ഥന (വജ്ജഹ്തു)',
      titleAr: 'دُعَاءُ الِاسْتِفْتَاحِ (وَجَّهْتُ)',
      arabic:
          'وَجَّهْتُ وَجْهِيَ لِلَّذِي فَطَرَ السَّمَوَاتِ وَالْأَرْضَ حَنِيفًا مُسْلِمًا وَمَا أَنَا مِنَ الْمُشْرِكِينَ ۝ إِنَّ صَلَاتِي وَنُسُكِي وَمَحْيَايَ وَمَمَاتِي لِلَّهِ رَبِّ الْعَالَمِينَ ۝ لَا شَرِيكَ لَهُ وَبِذَلِكَ أُمِرْتُ وَأَنَا مِنَ الْمُسْلِمِينَ ۝',
      translationEn:
          'I have turned my face toward He who created the heavens and the earth, inclining toward truth, submitting as a Muslim, and I am not of those who associate partners with Allah. Indeed, my prayer, my rites of sacrifice, my living and my dying are for Allah, Lord of the worlds. No partner has He. And this I have been commanded, and I am of the Muslims.',
      translationMl:
          'ആകാശഭൂമികളെ സൃഷ്ടിച്ചവനിലേക്ക് സത്യനിഷ്ഠനായ മുസ്‌ലിമായി എന്റെ മുഖം ഞാൻ തിരിച്ചിരിക്കുന്നു; ഞാൻ ബഹുദൈവവിശ്വാസികളിൽ പെട്ടവനല്ല. തീർച്ചയായും എന്റെ നിസ്കാരവും ആരാധനകളും ജീവിതവും മരണവും ലോകരക്ഷിതാവായ അല്ലാഹുവിന്നുള്ളതാണ്. അവന് യാതൊരു പങ്കുകാരുമില്ല. അതു കൊണ്ടാണ് ഞാൻ കൽപ്പിക്കപ്പെട്ടിട്ടുള്ളത്; ഞാൻ മുസ്‌ലിംകളിൽ പെട്ടവനുമാണ്.',
      reference: 'Sahih Muslim 771 · Inside Salah (After Takbir)',
    ),
    PrayerDuaItem(
      id: 'inside_salah_tahiyyat',
      section: PrayerDuaSection.insideSalah,
      titleEn: 'Tashahhud (At-Tahiyyat)',
      titleMl: 'അത്തഹിയ്യാത്ത്',
      titleAr: 'التَّشَهُّدُ (التَّحِيَّاتُ)',
      arabic:
          'التَّحِيَّاتُ الْمُبَارَكَاتُ الصَّلَوَاتُ الطَّيِّبَاتُ لِلَّهِ السَّلَامُ عَلَيْكَ أَيُّهَا النَّبِيُّ وَرَحْمَةُ اللَّهِ وَبَرَكَاتُهُ السَّلَامُ عَلَيْنَا وَعَلَى عِبَادِ اللَّهِ الصَّالِحِينَ ۝ أَشْهَدُ أَنْ لَا إِلَهَ إِلَّا اللَّهُ وَأَشْهَدُ أَنَّ مُحَمَّدًا رَسُولُ اللَّهِ ۝',
      translationEn:
          'All greetings, blessings, prayers, and pure things are for Allah. Peace be upon you, O Prophet, and the mercy of Allah and His blessings. Peace be upon us and upon the righteous servants of Allah. I bear witness that there is no deity worthy of worship except Allah, and I bear witness that Muhammad is the Messenger of Allah.',
      translationMl:
          'എല്ലാ അഭിവാദ്യങ്ങളും ബറകത്തുകളും പ്രാർത്ഥനകളും നല്ല വാക്കുകളും അല്ലാഹുവിന്നുള്ളതാണ്. പ്രവാചകരേ, അവിടുത്തേക്ക് അല്ലാഹുവിന്റെ സമാധാനവും കാരുണ്യവും അനുഗ്രഹങ്ങളും ഉണ്ടാകട്ടെ. ഞങ്ങൾക്കും അല്ലാഹുവിന്റെ സജ്ജനങ്ങളായ അടിമകൾക്കും സമാധാനമുണ്ടാകട്ടെ. അല്ലാഹുവല്ലാതെ ആരാധനയ്ക്കർഹൻ മറ്റാരുമില്ലെന്നും മുഹമ്മദ് നബി(സ) അല്ലാഹുവിന്റെ ദൂതനാണെന്നും ഞാൻ സാക്ഷ്യം വഹിക്കുന്നു.',
      reference: 'Sahih Muslim 403 · Shafi\'i Sitting Tashahhud',
    ),
    PrayerDuaItem(
      id: 'inside_salah_salawat',
      section: PrayerDuaSection.insideSalah,
      titleEn: 'Salawat Ibrahimiyyah',
      titleMl: 'സ്വലാത്ത് ഇബ്‌റാഹീമിയ്യ',
      titleAr: 'الصَّلَاةُ الْإِبْرَاهِيمِيَّةُ',
      arabic:
          'اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ كَمَا صَلَّيْتَ عَلَى إِبْرَاهِيمَ وَعَلَى آلِ إِبْرَاهِيمَ وَبَارِكْ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ كَمَا بَارَكْتَ عَلَى إِبْرَاهِيمَ وَعَلَى آلِ إِبْرَاهِيمَ فِي الْعَالَمِينَ إِنَّكَ حَمِيدٌ مَجِيدٌ ۝',
      translationEn:
          'O Allah, send blessings upon Muhammad and upon the family of Muhammad, as You sent blessings upon Ibrahim and upon the family of Ibrahim. And grant abundance upon Muhammad and upon the family of Muhammad, as You granted abundance upon Ibrahim and upon the family of Ibrahim throughout the worlds. Indeed, You are Praiseworthy and Glorious.',
      translationMl:
          'അല്ലാഹുവേ, ഇബ്‌റാഹീം നബി(അ)യ്ക്കും കുടുംബത്തിനും നീ സ്വലാത്ത് വർഷിച്ചത് പോലെ മുഹമ്മദ് നബി(സ)ക്കും കുടുംബത്തിനും നീ സ്വലാത്ത് വർഷിക്കേണമേ. ലോകരിൽ വെച്ച് ഇബ്‌റാഹീം നബി(അ)യ്ക്കും കുടുംബത്തിനും നീ ബറകത്ത് നൽകിയത് പോലെ മുഹമ്മദ് നബി(സ)ക്കും കുടുംബത്തിനും നീ ബറകത്ത് നൽകേണമേ. തീർച്ചയായും നീ സ്തുത്യർഹനും മഹത്വമുള്ളവനുമാണ്.',
      reference: 'Sahih al-Bukhari 3370 · Sahih Muslim 405',
    ),
    PrayerDuaItem(
      id: 'inside_salah_before_salam',
      section: PrayerDuaSection.insideSalah,
      titleEn: 'Dua Before Salam',
      titleMl: 'സലാം വീട്ടുന്നതിന് മുമ്പുള്ള ദുആ',
      titleAr: 'الدُّعَاءُ قَبْلَ السَّلَامِ',
      arabic:
          'اللَّهُمَّ اغْفِرْ لِي مَا قَدَّمْتُ وَمَا أَخَّرْتُ وَمَا أَسْرَرْتُ وَمَا أَعْلَنْتُ وَمَا أَسْرَفْتُ وَمَا أَنْتَ أَعْلَمُ بِهِ مِنِّي إِنَّكَ أَنْتَ الْمُقَدِّمُ وَأَنْتَ الْمُؤَخِّرُ لَا إِلَهَ إِلَّا أَنْتَ ۝ اللَّهُمَّ إِنِّي أَعُوذُ بِكَ مِنْ عَذَابِ الْقَبْرِ وَمِنْ عَذَابِ النَّارِ ۝ وَمِنْ فِتْنَةِ الْمَحْيَا وَالْمَمَاتِ وَمِنْ فِتْنَةِ الْمَسِيحِ الدَّجَّالِ ۝',
      translationEn:
          'O Allah, forgive me what I have put forward and what I have delayed, what I have concealed and what I have revealed, what I have done in excess, and what You know better than I. You are the One who brings forward and the One who puts back; there is no deity worthy of worship except You. O Allah, I seek refuge in You from the punishment of the grave, from the punishment of the Fire, from the trials of life and death, and from the trial of the False Messiah (Dajjal).',
      translationMl:
          'അല്ലാഹുവേ, ഞാൻ മുൻകൂട്ടി ചെയ്തതും പിന്തിപ്പിച്ചതും, രഹസ്യമാക്കിയതും പരസ്യമാക്കിയതും, അതിരുകവിഞ്ഞതും, എന്നേക്കാൾ നന്നായി നിനക്കറിയുന്നതുമായ എന്റെ എല്ലാ തെറ്റുകളും നീ പൊറുത്തുതരേണമേ. മുന്നോട്ടാക്കുന്നവനും പിന്നോട്ടാക്കുന്നവനും നീയാണ്; നീയല്ലാതെ മറ്റൊരു ആരാധ്യനില്ല. അല്ലാഹുവേ, ഖബ്റിലെ ശിക്ഷയിൽ നിന്നും നരകശിക്ഷയിൽ നിന്നും ജീവിതത്തിന്റെയും മരണത്തിന്റെയും ഫിത്നകളിൽ നിന്നും മസീഹുദ്ദജ്ജാലിന്റെ ഫിത്നയിൽ നിന്നും നിന്നോട് ഞാൻ അഭയം തേടുന്നു.',
      reference: 'Sahih Muslim 771 & 588',
    ),
    PrayerDuaItem(
      id: 'inside_salah_qunut',
      section: PrayerDuaSection.insideSalah,
      titleEn: 'Qunut (Subh Prayer)',
      titleMl: 'ഖുനൂത്ത്',
      titleAr: 'دُعَاءُ الْقُنُوتِ',
      arabic:
          'اللَّهُمَّ اهْدِنِي فِيمَنْ هَدَيْتَ ۝ وَعَافِنِي فِيمَنْ عَافَيْتَ ۝ وَتَوَلَّنِي فِيمَنْ تَوَلَّيْتَ ۝ وَبَارِكْ لِي فِيمَا أَعْطَيْتَ ۝ وَقِنِي شَرَّ مَا قَضَيْتَ ۝ فَإِنَّكَ تَقْضِي وَلَا يُقْضَى عَلَيْكَ ۝ وَإِنَّهُ لَا يَذِلُّ مَنْ وَالَيْتَ ۝ وَلَا يَعِزُّ مَنْ عَادَيْتَ ۝ تَبَارَكْتَ رَبَّنَا وَتَعَالَيْتَ ۝ فَلَكَ الْحَمْدُ عَلَى مَا قَضَيْتَ ۝ أَسْتَغْفِرُكَ وَأَتُوبُ إِلَيْكَ ۝ وَصَلَّى اللَّهُ عَلَى خَيْرِ خَلْقِهِ سَيِّدِنَا مُحَمَّدٍ النَّبِيِّ الْأُمِّيِّ وَعَلَى آلِهِ وَصَحْبِهِ وَسَلَّمَ ۝ رَبِّ اغْفِرْ وَارْحَمْ وَأَنْتَ خَيْرُ الرَّاحِمِينَ ۝',
      translationEn:
          'O Allah, guide me among those You have guided, grant me well-being among those You have granted well-being, take me into Your care among those You have taken into Your care, bless me in what You have given, and protect me from the evil of what You have decreed. For You decree and none can decree against You; none whom You befriend is ever humiliated, and none whom You oppose is ever honored. Blessed are You, our Lord, and Exalted. To You belongs all praise for what You have decreed; I seek Your forgiveness and repent to You. May Allah send blessings and peace upon the best of His creation, our master Muhammad, the unlettered Prophet, and upon his family and companions. My Lord, forgive and have mercy, for You are the Best of the merciful.',
      translationMl:
          'അല്ലാഹുവേ, നീ സന്മാർഗ്ഗം നൽകിയവരിൽ ഉൾപ്പെടുത്തി എന്നെയും സന്മാർഗ്ഗത്തിലാക്കേണമേ. നീ സൗഖ്യം നൽകിയവരിൽ ഉൾപ്പെടുത്തി എനിക്കും സൗഖ്യം നൽകേണമേ. നീ സംരക്ഷിച്ചവരിൽ ഉൾപ്പെടുത്തി എന്നെയും സംരക്ഷിക്കേണമേ. നീ നൽകിയതിൽ എനിക്ക് ബറകത്ത് നൽകേണമേ. നീ വിധിച്ചതിന്റെ തിന്മയിൽ നിന്ന് എന്നെ കാക്കേണമേ. തീർച്ചയായും നീ വിധിക്കും; നിനക്കെതിരിൽ ആരും വിധിക്കുകയില്ല. നീ മിത്രമാക്കിയവൻ നിന്ദ്യനാകുകയില്ല; നീ ശത്രുവാക്കിയവൻ പ്രതാപശാലിയാകുകയുമില്ല. ഞങ്ങളുടെ നാഥാ, നീ അനുഗ്രഹപൂർണ്ണനും അത്യുന്നതനുമാണ്. നീ വിധിച്ച കാര്യങ്ങൾക്ക് നിനക്കാണ് സർവ്വസ്തുതിയും. നിന്നോട് ഞാൻ പാപമോചനം തേടുകയും പശ്ചാത്തപിച്ച് മടങ്ങുകയും ചെയ്യുന്നു. നിന്റെ സൃഷ്ടികളിൽ ഉത്തമനായ മുഹമ്മദ് നബി(സ)ക്കും കുടുംബത്തിനും അനുയായികൾക്കും അല്ലാഹുവിന്റെ സ്വലാത്തും സലാമും ഉണ്ടാകട്ടെ. എന്റെ നാഥാ, നീ പൊറുക്കുകയും കരുണ ചെയ്യുകയും ചെയ്യേണമേ; നീ കരുണ ചെയ്യുന്നവരിൽ വെച്ച് ഏറ്റവും ഉത്തമനാണ്.',
      reference: 'Sunan Abi Dawud 1425 · Shafi\'i Subh Qunut',
    ),
  ];

  // ===========================================================================
  // 2. AFTER SALAH ADHKAR (നിസ്കാരത്തിന് ശേഷമുള്ള ദിക്റുകൾ)
  // ===========================================================================

  static const List<PrayerDuaItem> afterSalahItems = [
    PrayerDuaItem(
      id: 'after_salah_booklet_istighfar',
      section: PrayerDuaSection.afterSalah,
      titleEn: 'Istighfar (3×)',
      titleMl: 'അസ്തഗ്ഫിറുല്ലാഹ് (3 പ്രാവശ്യം)',
      titleAr: 'الِاسْتِغْفَارُ',
      arabic: 'أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ',
      translationEn: 'I seek forgiveness from Allah, the Supreme.',
      translationMl: 'മഹാനായ അല്ലാഹുവിനോട് ഞാൻ പാപമോചനം തേടുന്നു.',
      reference: 'After Salam · Recite 3 times',
      targetCount: 3,
    ),
    PrayerDuaItem(
      id: 'after_salah_booklet_salam_ainni',
      section: PrayerDuaSection.afterSalah,
      titleEn: 'Repentance, Antas-Salam & A‘inni',
      titleMl: 'അല്ലാഹുമ്മ അൻതസ്സലാം & അഇന്നീ',
      titleAr: 'اللَّهُمَّ أَنْتَ السَّلَامُ وَأَعِنِّي',
      arabic:
          'الَّذِي لَا إِلَهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۝ مِنْ كُلِّ ذَنْبٍ وَخَطِيئَةٍ وَأَتُوبُ إِلَيْهِ وَأَسْأَلُهُ التَّوْبَةَ اللَّهُمَّ أَنْتَ السَّلَامُ وَمِنْكَ السَّلَامُ ۝ تَبَارَكْتَ يَا ذَا الْجَلَالِ وَالْإِكْرَامِ ۝ اللَّهُمَّ أَعِنِّي عَلَى ذِكْرِكَ وَشُكْرِكَ وَحُسْنِ عِبَادَتِكَ وَتَوْفِيقِ طَاعَتِكَ وَإِيمَانِكَ يَا اللَّهُ ۝',
      translationEn:
          'Besides Whom there is no deity, the Ever-Living, the Sustainer of all existence, from every sin and error; I repent to Him and ask Him for repentance. O Allah, You are Peace and from You comes peace; Blessed are You, O Possessor of majesty and honor. O Allah, help me to remember You, to give thanks to You, to worship You in the best manner, and grant me success in obeying You and steadfastness in Your faith, O Allah.',
      translationMl:
          'അവനല്ലാതെ ആരാധ്യനില്ലാത്ത, എന്നെന്നും ജീവിച്ചിരിക്കുന്നവനും സർവ്വവും നിയന്ത്രിക്കുന്നവനുമായ അല്ലാഹുവിനോട് എല്ലാ പാപങ്ങളിൽ നിന്നും തെറ്റുകളിൽ നിന്നും ഞാൻ പാപമോചനം തേടുകയും തൗബ ചെയ്ത് മടങ്ങുകയും അവനോട് തൗബ ചോദിക്കുകയും ചെയ്യുന്നു. അല്ലാഹുവേ, നീയാണ് സമാധാനം; നിന്നിൽ നിന്നാണ് സമാധാനം. മഹത്വവും ആദരവും ഉടയവനേ, നീ അനുഗ്രഹപൂർണ്ണനാണ്. അല്ലാഹുവേ, നിന്നെ ഓർക്കുവാനും നിനക്ക് നന്ദി കാണിക്കുവാനും നിന്നെ ഭംഗിയായി ആരാധിക്കുവാനും നിന്നെ അനുസരിക്കുവാനും നിന്റെ ഈമാനിൽ ഉറച്ചുനിൽക്കുവാനും എനിക്ക് നീ സഹായം നൽകേണമേ, യാ അല്ലാഹ്.',
      reference: 'Sahih Muslim 591 · Sunan Abi Dawud 1522',
    ),
    PrayerDuaItem(
      id: 'after_salah_booklet_ayat_kursi',
      section: PrayerDuaSection.afterSalah,
      titleEn: 'Ayat al-Kursi (2:255)',
      titleMl: 'ആയത്തുൽ കുർസി',
      titleAr: 'آيَةُ الْكُرْسِيِّ',
      arabic:
          'اللَّهُ لَا إِلَهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ لَّهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ مَن ذَا الَّذِي يَشْفَعُ عِندَهُ إِلَّا بِإِذْنِهِ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا خَلْفَهُمْ وَلَا يُحِيطُونَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ وَلَا يَؤُودُهُ حِفْظُهُمَا وَهُوَ الْعَلِيُّ الْعَظِيمُ ۝',
      translationEn:
          'Allah — there is no deity except Him, the Ever-Living, the Sustainer of all existence. Neither drowsiness overtakes Him nor sleep. To Him belongs whatever is in the heavens and whatever is on the earth. Who is it that can intercede with Him except by His permission? He knows what is before them and what will be after them, and they encompass not a thing of His knowledge except for what He wills. His Kursi extends over the heavens and the earth, and their preservation tires Him not. And He is the Most High, the Most Great.',
      translationMl:
          'അല്ലാഹു — അവനല്ലാതെ ആരാധ്യനില്ല. എന്നെന്നും ജീവിച്ചിരിക്കുന്നവനും സർവ്വവും നിയന്ത്രിക്കുന്നവനുമാണ് അവൻ. മയക്കമോ ഉറക്കമോ അവനെ പിടികൂടുകയില്ല. ആകാശഭൂമികളിലുള്ളതെല്ലാം അവന്റേതാണ്. അവന്റെ അനുവാദപ്രകാരമല്ലാതെ അവന്റെ അടുക്കൽ ശുപാർശ നടത്താൻ ആർക്ക് കഴിയും? അവരുടെ മുന്നിലുള്ളതും പിന്നിലുള്ളതും അവൻ അറിയുന്നു. അവൻ ഉദ്ദേശിച്ചതല്ലാതെ അവന്റെ അറിവിൽ നിന്ന് ഒന്നും തന്നെ അവർക്ക് ഉൾക്കൊള്ളാനാകില്ല. അവന്റെ കുർസി ആകാശഭൂമികളോളം വിശാലമാണ്. അവയുടെ സംരക്ഷണം അവന് ഭാരമാവുകയേയില്ല. അവൻ ഉന്നതനും മഹാനുമാണ്.',
      reference: 'Surah Al-Baqarah 2:255 · An-Nasa\'i al-Kubra 9928',
    ),
    PrayerDuaItem(
      id: 'after_salah_booklet_subhanallah',
      section: PrayerDuaSection.afterSalah,
      titleEn: 'SubhanAllah (33×)',
      titleMl: 'സുബ്ഹാനല്ലാഹ് (33 പ്രാവശ്യം)',
      titleAr: 'التَّسْبِيحُ',
      arabic: 'سُبْحَانَ اللَّهِ',
      translationEn: 'Glory be to Allah (free from all imperfection).',
      translationMl: 'അല്ലാഹു സർവ്വ ന്യൂനതകളിൽ നിന്നും പരിശുദ്ധനാണ്.',
      reference: 'Sahih Muslim 597 · Recite 33 times',
      targetCount: 33,
    ),
    PrayerDuaItem(
      id: 'after_salah_booklet_alhamdulillah',
      section: PrayerDuaSection.afterSalah,
      titleEn: 'Alhamdulillah (33×)',
      titleMl: 'അൽഹംദുലില്ലാഹ് (33 പ്രാവശ്യം)',
      titleAr: 'التَّحْمِيدُ',
      arabic: 'الْحَمْدُ لِلَّهِ',
      translationEn: 'All praise is due to Allah.',
      translationMl: 'സർവ്വസ്തുതിയും അല്ലാഹുവിന്നാണ്.',
      reference: 'Sahih Muslim 597 · Recite 33 times',
      targetCount: 33,
    ),
    PrayerDuaItem(
      id: 'after_salah_booklet_allahu_akbar',
      section: PrayerDuaSection.afterSalah,
      titleEn: 'Allahu Akbar (33×)',
      titleMl: 'അല്ലാഹു അക്ബർ (33 പ്രാവശ്യം)',
      titleAr: 'التَّكْبِيرُ',
      arabic: 'اللَّهُ أَكْبَرُ',
      translationEn: 'Allah is the Greatest.',
      translationMl: 'അല്ലാഹു ഏറ്റവും വലിയവനാണ്.',
      reference: 'Sahih Muslim 597 · Recite 33 times',
      targetCount: 33,
    ),
    PrayerDuaItem(
      id: 'after_salah_booklet_tahlil_la_mania',
      section: PrayerDuaSection.afterSalah,
      titleEn: 'Tahlil Completion & La Mani‘a',
      titleMl: 'തഹ്‌ലീൽ പൂർത്തീകരണവും ലാ മാനിഅയും',
      titleAr: 'التَّهْلِيلُ وَلَا مَانِعَ',
      arabic:
          'لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ ۝ اللَّهُمَّ لَا مَانِعَ لِمَا أَعْطَيْتَ وَلَا مُعْطِيَ لِمَا مَنَعْتَ وَلَا يَنْفَعُ ذَا الْجَدِّ مِنْكَ الْجَدُّ ۝',
      translationEn:
          'There is no deity worthy of worship except Allah alone, without any partner. To Him belongs the dominion and to Him belongs all praise, and He is over all things competent. O Allah, none can withhold what You have given, and none can give what You have withheld, and no fortune or greatness can benefit its possessor against You.',
      translationMl:
          'ഏകനായ അല്ലാഹുവല്ലാതെ ആരാധ്യനില്ല; അവന് യാതൊരു പങ്കുകാരുമില്ല. ആധിപത്യവും സ്തുതിയും അവന്നുള്ളതാണ്; അവൻ എല്ലാ കാര്യങ്ങൾക്കും കഴിവുള്ളവനാണ്. അല്ലാഹുവേ, നീ നൽകിയത് തടയാൻ ആരുമില്ല; നീ തടഞ്ഞത് നൽകാനും ആരുമില്ല. ഭാഗ്യവാനായ ഒരാൾക്കും നിന്റെ പക്കൽ അവന്റെ സമ്പത്തോ പ്രതാപമോ പ്രയോജനപ്പെടുകയില്ല.',
      reference: 'Sahih al-Bukhari 844 · Sahih Muslim 597',
    ),
    PrayerDuaItem(
      id: 'after_salah_booklet_kalimah_10',
      section: PrayerDuaSection.afterSalah,
      titleEn: 'La ilaha illallah (10×)',
      titleMl: 'ലാ ഇലാഹ ഇല്ലല്ലാഹ് (10 പ്രാവശ്യം)',
      titleAr: 'لَا إِلَهَ إِلَّا اللَّهُ',
      arabic: 'لَا إِلَهَ إِلَّا اللَّهُ',
      translationEn: 'There is no deity worthy of worship except Allah.',
      translationMl: 'അല്ലാഹുവല്ലാതെ ആരാധനയ്ക്കർഹൻ മറ്റാരുമില്ല.',
      reference: 'After Salah Dhikr · Recite 10 times',
      targetCount: 10,
    ),
  ];

  // ===========================================================================
  // 3. GENERAL / COMMON DUA (പൊതുവായ ദുആ)
  // ===========================================================================

  static const List<PrayerDuaItem> generalDuaItems = [
    PrayerDuaItem(
      id: 'general_common_opening_ref',
      section: PrayerDuaSection.generalDua,
      titleEn: commonOpeningTitleEn,
      titleMl: commonOpeningTitleMl,
      titleAr: commonOpeningTitleAr,
      arabic: commonOpeningArabic,
      translationEn: commonOpeningEn,
      translationMl: commonOpeningMl,
      reference: 'Shared Opening · Used in Subh, Dhuhr, Asr, Maghrib & Isha',
    ),
    PrayerDuaItem(
      id: 'general_common_closing_ref',
      section: PrayerDuaSection.generalDua,
      titleEn: commonClosingTitleEn,
      titleMl: commonClosingTitleMl,
      titleAr: commonClosingTitleAr,
      arabic: commonClosingArabic,
      translationEn: commonClosingEn,
      translationMl: commonClosingMl,
      reference: 'Shared Closing · Used in Subh, Dhuhr, Asr, Maghrib & Isha',
    ),
    PrayerDuaItem(
      id: 'dua_after_five_prayers_full',
      section: PrayerDuaSection.generalDua,
      titleEn: 'Complete General Dua After Every Fard Prayer',
      titleMl: 'നിസ്കാര ശേഷമുള്ള പൂർണ്ണമായ പൊതുവായ ദുആ',
      titleAr: 'الدُّعَاءُ الْعَامُّ بَعْدَ الصَّلَوَاتِ الْخَمْسِ',
      arabic:
          'الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝ اللَّهُمَّ صَلِّ عَلَى سَيِّدِنَا مُحَمَّدٍ وَعَلَى آلِ سَيِّدِنَا مُحَمَّدٍ ۝ اللَّهُمَّ اغْفِرْ لِي ذُنُوبِي وَخَطَايَايَ كُلَّهَا ۝ اللَّهُمَّ انْعِشْنِي وَاجْبُرْنِي وَاهْدِنِي لِصَالِحِ الْأَعْمَالِ وَالْأَخْلَاقِ ۝ إِنَّهُ لَا يَهْدِي لِصَالِحِهَا وَلَا يَصْرِفُ سَيِّئَهَا إِلَّا أَنْتَ تَوَفَّنِي مُسْلِمًا وَأَلْحِقْنِي بِالصَّالِحِينَ ۝ رَبَّنَا آتِنَا فِي الدُّنْيَا حَسَنَةً وَفِي الْآخِرَةِ حَسَنَةً وَقِنَا عَذَابَ النَّارِ ۝ اللَّهُمَّ اغْفِرْ لِي وَلِوَالِدَيَّ رَبِّ ارْحَمْهُمَا كَمَا رَبَّيَانِي صَغِيرًا ۝ آمِينَ بِرَحْمَتِكَ يَا أَرْحَمَ الرَّاحِمِينَ ۝ وَصَلَّى اللَّهُ وَسَلَّمَ عَلَى خَيْرِ خَلْقِهِ سَيِّدِنَا مُحَمَّدٍ وَعَلَى آلِهِ وَصَحْبِهِ أَجْمَعِينَ ۝ وَالْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝',
      translationEn:
          'All praise is due to Allah, Lord of the worlds. O Allah, send blessings upon our master Muhammad and his family. O Allah, forgive all my sins and mistakes. O Allah, uplift me, mend my brokenness, and guide me to righteous deeds and noble character; none guides to what is righteous nor turns away what is evil except You. Cause me to die as a Muslim and join me with the righteous. Our Lord, grant us good in this world and the Hereafter, and protect us from the Fire. Forgive me and my parents and have mercy upon them as they raised me when I was small. Ameen, by Your mercy, O Most Merciful. May Allah send blessings and peace upon the best of His creation, our master Muhammad, his family and all his companions, and all praise is due to Allah, Lord of the worlds.',
      translationMl:
          'ലോകരക്ഷിതാവായ അല്ലാഹുവിനാണ് സർവ്വസ്തുതിയും. അല്ലാഹുവേ, മുഹമ്മദ് നബി(സ)ക്കും കുടുംബത്തിനും നീ സ്വലാത്ത് വർഷിക്കേണമേ. എന്റെ എല്ലാ പാപങ്ങളും തെറ്റുകളും നീ പൊറുത്തുതരേണമേ. എന്നെ ഉണർത്തുകയും കുറവുകൾ പരിഹരിക്കുകയും സൽകർമ്മങ്ങളിലേക്കും ഉത്തമ സ്വഭാവങ്ങളിലേക്കും എന്നെ നയിക്കുകയും ചെയ്യേണമേ. എന്നെ മുസ്‌ലിമായി മരിപ്പിക്കുകയും സജ്ജനങ്ങളോടൊപ്പം ചേർക്കുകയും ചെയ്യേണമേ. ഇഹത്തിലും പരത്തിലും ഞങ്ങൾക്ക് നന്മ നൽകുകയും നരകത്തിൽ നിന്ന് കാക്കുകയും ചെയ്യേണമേ. എനിക്കും എന്റെ മാതാപിതാക്കൾക്കും പൊറുത്തുതരികയും ചെറുപ്പത്തിൽ അവർ എന്നെ വളർത്തിയത് പോലെ അവർക്ക് കരുണ ചെയ്യുകയും ചെയ്യേണമേ. ആമീൻ, കരുണ ചെയ്യുന്നവരിൽ ഏറ്റവും വലിയവനേ. ലോകരക്ഷിതാവായ അല്ലാഹുവിനാണ് സർവ്വസ്തുതിയും.',
      reference: 'After Five Daily Prayers · Traditional Shafi\'i Litany',
    ),
  ];

  // ===========================================================================
  // 4. FIVE DAILY PRAYER DUAS (5 നേരത്തെ പ്രത്യേക ദുആകൾ)
  //    Each stores only its UNIQUE middle section, with hasSharedOpening and
  //    hasSharedClosing = true so repeated text stays optional/collapsible.
  // ===========================================================================

  static const List<PrayerDuaItem> fiveDailyPrayerItems = [
    PrayerDuaItem(
      id: 'prayer_dua_subh',
      section: PrayerDuaSection.fivePrayers,
      prayerSlot: DailyPrayerSlot.subh,
      titleEn: 'Dua After Subh (Fajr) Prayer',
      titleMl: 'സുബ്ഹിന് ശേഷമുള്ള ദുആ',
      titleAr: 'دُعَاءُ بَعْدَ صَلَاةِ الصُّبْحِ',
      arabic:
          'اللَّهُمَّ اجْعَلْ صَبَاحَنَا هَذَا صَبَاحًا مُبَارَكًا إِلَى الْخَيْرِ قَرِيبًا وَعَنِ الشَّرِّ بَعِيدًا لَا خَاسِئًا وَلَا خَاسِرًا ۝ اللَّهُمَّ إِنَّا نَسْأَلُكَ خَيْرَ الصَّبَاحِ وَخَيْرَ الْمَسَاءِ وَخَيْرَ الْقَدْرِ وَخَيْرَ اللَّيْلِ وَخَيْرَ النَّهَارِ وَخَيْرَ مَا جَرَى بِهِ الْقَلَمُ ۝ اللَّهُمَّ إِنَّا نَعُوذُ بِكَ مِنْ شَرِّ الصَّبَاحِ وَشَرِّ الْمَسَاءِ وَشَرِّ مَا جَرَى بِهِ الْقَلَمُ ۝ اللَّهُمَّ اجْعَلْ صَبَاحَنَا هَذَا صَبَاحَ الصَّالِحِينَ ۝ وَأَلْسِنَتَنَا أَلْسِنَةَ الذَّاكِرِينَ ۝ وَقُلُوبَنَا قُلُوبَ الْخَاشِعِينَ وَأَبْدَانَنَا أَبْدَانَ الْمُطِيعِينَ ۝ وَأَعْمَالَنَا أَعْمَالَ الْمُتَّقِينَ ۝ وَنَبِّهْنَا عَنْ نَوْمَةِ الْغَافِلِينَ ۝ اللَّهُمَّ شَارِكْنَا فِي دُعَاءِ الْمُؤْمِنِينَ ۝ وَشَارِكْنَا فِي دُعَاءِ الصَّالِحِينَ ۝ رَبَّنَا اغْفِرْ لَنَا وَلِإِخْوَانِنَا الَّذِينَ سَبَقُونَا بِالْإِيمَانِ ۝ وَلَا تَجْعَلْ فِي قُلُوبِنَا غِلًّا لِلَّذِينَ آمَنُوا رَبَّنَا إِنَّكَ رَؤُوفٌ رَحِيمٌ ۝',
      translationEn:
          'O Allah, make this morning of ours a blessed morning, close to goodness and far from evil, neither disgraced nor lost. O Allah, we ask You for the good of the morning, the good of the evening, the good of destiny, the good of the night, the good of the day, and the good of whatever the Pen has written. O Allah, we seek refuge in You from the evil of the morning, the evil of the evening, and the evil of whatever the Pen has written. O Allah, make this morning of ours the morning of the righteous, our tongues the tongues of those who remember You, our hearts the hearts of the humble, our bodies the bodies of the obedient, and our deeds the deeds of the God-fearing. Awaken us from the slumber of the heedless. O Allah, include us in the supplications of the believers and include us in the supplications of the righteous. Our Lord, forgive us and our brothers who preceded us in faith, and do not place in our hearts any resentment toward those who believe; our Lord, indeed You are Kind and Merciful.',
      translationMl:
          'അല്ലാഹുവേ, ഞങ്ങളുടെ ഈ പ്രഭാതത്തെ അനുഗ്രഹീതമായതും നന്മയോട് അടുത്തതും തിന്മയിൽ നിന്ന് അകന്നതും നിന്ദ്യമോ നഷ്ടമോ ഇല്ലാത്തതുമായ പ്രഭാതമാക്കേണമേ. അല്ലാഹുവേ, പ്രഭാതത്തിന്റെയും സന്ധ്യയുടെയും വിധിയുടെയും രാത്രിയുടെയും പകലിന്റെയും ഖലം (പേന) രേഖപ്പെടുത്തിയതിന്റെയും നന്മ നിന്നോട് ഞങ്ങൾ ചോദിക്കുന്നു. പ്രഭാതത്തിന്റെയും സന്ധ്യയുടെയും ഖലം രേഖപ്പെടുത്തിയതിന്റെയും തിന്മയിൽ നിന്ന് നിന്നോട് ഞങ്ങൾ അഭയം തേടുന്നു. അല്ലാഹുവേ, ഞങ്ങളുടെ ഈ പ്രഭാതത്തെ സജ്ജനങ്ങളുടെ പ്രഭാതവും ഞങ്ങളുടെ നാവുകളെ ദിക്റ് ചൊല്ലുന്നവരുടെ നാവുകളും ഞങ്ങളുടെ ഹൃദയങ്ങളെ ഭക്തിയുള്ളവരുടെ ഹൃദയങ്ങളും ഞങ്ങളുടെ ശരീരങ്ങളെ അനുസരണയുള്ളവരുടെ ശരീരങ്ങളും ഞങ്ങളുടെ കർമ്മങ്ങളെ തഖ്‌വയുള്ളവരുടെ കർമ്മങ്ങളും ആക്കേണമേ. അശ്രദ്ധരുടെ ഉറക്കത്തിൽ നിന്ന് ഞങ്ങളെ ഉണർത്തേണമേ. അല്ലാഹുവേ, വിശ്വാസികളുടെയും സജ്ജനങ്ങളുടെയും പ്രാർത്ഥനകളിൽ ഞങ്ങളെയും പങ്കാളികളാക്കേണമേ. ഞങ്ങളുടെ നാഥാ, ഞങ്ങൾക്കും വിശ്വാസത്തോടെ ഞങ്ങൾക്ക് മുമ്പേ കടന്നുപോയ ഞങ്ങളുടെ സഹോദരങ്ങൾക്കും നീ പൊറുത്തുതരേണമേ; വിശ്വാസികളോട് ഞങ്ങളുടെ ഹൃദയങ്ങളിൽ പക വെക്കരുതേ. തീർച്ചയായും നീ ദയാലുവും പരമകാരുണികനുമാണ്.',
      reference: 'Subh (Fajr) Special Dua',
      hasSharedOpening: true,
      hasSharedClosing: true,
    ),
    PrayerDuaItem(
      id: 'prayer_dua_dhuhr',
      section: PrayerDuaSection.fivePrayers,
      prayerSlot: DailyPrayerSlot.dhuhr,
      titleEn: 'Dua After Dhuhr Prayer',
      titleMl: 'ളുഹ്റിന് ശേഷമുള്ള ദുആ',
      titleAr: 'دُعَاءُ بَعْدَ صَلَاةِ الظُّهْرِ',
      arabic:
          'اللَّهُمَّ اكْتُبْ لِكُلِّ وَاحِدٍ مِنَّا بَرَاءَةً مِنَ النَّارِ وَأَمَانًا مِنَ الْعَذَابِ وَخَلَاصًا مِنَ الْحِسَابِ وَجَوَازًا عَلَى الصِّرَاطِ وَنَصِيبًا مِنَ الْجَنَّةِ وَالْفَوْزَ بِالْجَنَّةِ وَالنَّجَاةَ مِنَ النَّارِ ۝',
      translationEn:
          'O Allah, decree for every one of us freedom from the Fire, safety from punishment, release from harsh reckoning, smooth passage over the Sirat bridge, a share in Paradise, triumph with Paradise, and salvation from the Fire.',
      translationMl:
          'അല്ലാഹുവേ, ഞങ്ങളിൽ ഓരോരുത്തർക്കും നരകത്തിൽ നിന്നുള്ള മോചനവും, ശിക്ഷയിൽ നിന്നുള്ള സുരക്ഷിതത്വവും, വിചാരണയിൽ നിന്നുള്ള രക്ഷയും, സ്വിറാത്ത് പാലത്തിലൂടെയുള്ള കടന്നുപോക്കും, സ്വർഗ്ഗത്തിലെ വിഹിതവും, സ്വർഗ്ഗവിജയവും, നരകത്തിൽ നിന്നുള്ള മോചനവും നീ രേഖപ്പെടുത്തേണമേ.',
      reference: 'Dhuhr Special Dua',
      hasSharedOpening: true,
      hasSharedClosing: true,
    ),
    PrayerDuaItem(
      id: 'prayer_dua_asr',
      section: PrayerDuaSection.fivePrayers,
      prayerSlot: DailyPrayerSlot.asr,
      titleEn: 'Dua After Asr Prayer',
      titleMl: 'അസ്വറിന് ശേഷമുള്ള ദുആ',
      titleAr: 'دُعَاءُ بَعْدَ صَلَاةِ الْعَصْرِ',
      arabic:
          'اللَّهُمَّ إِنِّي أَسْأَلُكَ سَلَامَةً فِي الدِّينِ وَعَافِيَةً فِي الْجَسَدِ وَزِيَادَةً فِي الْعِلْمِ وَبَرَكَةً فِي الرِّزْقِ وَصِحَّةً فِي الْجِسْمِ إِلَهَنَا تَوْبَةً قَبْلَ الْمَوْتِ ۝ وَرَاحَةً عِنْدَ الْمَوْتِ ۝ وَمَغْفِرَةً بَعْدَ الْمَوْتِ ۝ يَا سَامِعَ كُلِّ صَوْتٍ ۝ هَوِّنْ عَلَيْنَا سَكَرَاتِ الْمَوْتِ ۝ اللَّهُمَّ ارْحَمْ عَلَيْنَا بِالْإِيمَانِ عِنْدَ الْمَوْتِ ۝ رَبَّنَا اغْفِرْ لَنَا وَلِإِخْوَانِنَا الَّذِينَ سَبَقُونَا بِالْإِيمَانِ وَلَا تَجْعَلْ فِي قُلُوبِنَا غِلًّا لِلَّذِينَ آمَنُوا رَبَّنَا إِنَّكَ رَؤُوفٌ رَحِيمٌ ۝',
      translationEn:
          'O Allah, I ask You for safety in religion, well-being in the body, increase in knowledge, blessing in sustenance, and health in physical strength. Our Lord, grant us repentance before death, comfort at the time of death, and forgiveness after death. O Hearer of every voice, ease for us the pangs of death. O Allah, show mercy upon us by granting steadfast faith at death. Our Lord, forgive us and our brothers who preceded us in faith, and do not place in our hearts any resentment toward those who believe; our Lord, indeed You are Kind and Merciful.',
      translationMl:
          'അല്ലാഹുവേ, ദീനിൽ സുരക്ഷിതത്വവും ശരീരത്തിൽ സൗഖ്യവും അറിവിൽ വർദ്ധനവും ഉപജീവനത്തിൽ ബറകത്തും ശരീരത്തിന് ആരോഗ്യവും നിന്നോട് ഞാൻ ചോദിക്കുന്നു. ഞങ്ങളുടെ ആരാധ്യനേ, മരണത്തിന് മുമ്പ് തൗബയും മരണവേളയിൽ ആശ്വാസവും മരണശേഷം പാപമോചനവും നൽകേണമേ. എല്ലാ ശബ്ദങ്ങളും കേൾക്കുന്നവനേ, മരണവേദന (സകറാത്ത്) ഞങ്ങൾക്ക് എളുപ്പമാക്കി തരേണമേ. അല്ലാഹുവേ, മരണസമയത്ത് ഈമാനോടുകൂടി ഞങ്ങൾക്ക് നീ കരുണ ചെയ്യേണമേ. ഞങ്ങളുടെ നാഥാ, ഞങ്ങൾക്കും വിശ്വാസത്തോടെ ഞങ്ങൾക്ക് മുമ്പേ കടന്നുപോയ ഞങ്ങളുടെ സഹോദരങ്ങൾക്കും നീ പൊറുത്തുതരേണമേ; വിശ്വാസികളോട് ഞങ്ങളുടെ ഹൃദയങ്ങളിൽ പക വെക്കരുതേ. തീർച്ചയായും നീ ദയാലുവും പരമകാരുണികനുമാണ്.',
      reference: 'Asr Special Dua',
      hasSharedOpening: true,
      hasSharedClosing: true,
    ),
    PrayerDuaItem(
      id: 'prayer_dua_maghrib',
      section: PrayerDuaSection.fivePrayers,
      prayerSlot: DailyPrayerSlot.maghrib,
      titleEn: 'Dua After Maghrib Prayer',
      titleMl: 'മഗ്‌രിബിന് ശേഷമുള്ള ദുആ',
      titleAr: 'دُعَاءُ بَعْدَ صَلَاةِ الْمَغْرِبِ',
      arabic:
          'اللَّهُمَّ لَا تَقْتُلْنَا بِغَضَبِكَ وَلَا تُهْلِكْنَا بِعَذَابِكَ وَعَافِنَا قَبْلَ ذَلِكَ ۝ اللَّهُمَّ لَا تُؤَاخِذْنَا بِسُوءِ أَعْمَالِنَا وَلَا تُسَلِّطْ عَلَيْنَا مَنْ لَا يَرْحَمُنَا وَكُفَّ أَيْدِيَ الْكَافِرِينَ وَالْمُنَافِقِينَ وَالظَّالِمِينَ عَنَّا يَا خَفِيَّ الْأَلْطَافِ ۝ نَجِّنَا مِمَّا نَخَافُ ۝ اللَّهُمَّ يَا غَنِيُّ يَا حَمِيدُ يَا مُبْدِئُ يَا مُعِيدُ يَا رَحِيمُ يَا وَدُودُ ۝ أَغْنِنَا بِحَلَالِكَ عَنْ حَرَامِكَ ۝ وَبِطَاعَتِكَ عَنْ مَعْصِيَتِكَ ۝ وَبِفَضْلِكَ عَمَّنْ سِوَاكَ ۝ رَبَّنَا آتِنَا فِي الدُّنْيَا حَسَنَةً وَفِي الْآخِرَةِ حَسَنَةً وَقِنَا عَذَابَ النَّارِ ۝',
      translationEn:
          'O Allah, do not destroy us with Your anger, do not ruin us with Your punishment, and grant us pardon and well-being before that. O Allah, do not take us to task for the evil of our deeds, do not empower over us those who show us no mercy, and restrain the hands of disbelievers, hypocrites, and oppressors from us. O One of subtle kindnesses, save us from all that we fear. O Allah, O Self-Sufficient, O Praiseworthy, O Originator, O Restorer, O Most Merciful, O Most Loving — enrich us with Your lawful provision over the unlawful, with Your obedience over disobedience, and with Your bounty over all besides You. Our Lord, grant us good in this world and good in the Hereafter, and protect us from the punishment of the Fire.',
      translationMl:
          'അല്ലാഹുവേ, നിന്റെ കോപത്താൽ ഞങ്ങളെ നശിപ്പിക്കുകയോ നിന്റെ ശിക്ഷയാൽ തകർക്കുകയോ ചെയ്യരുതേ; അതിന് മുമ്പ് ഞങ്ങൾക്ക് സൗഖ്യവും മാപ്പും നൽകേണമേ. അല്ലാഹുവേ, ഞങ്ങളുടെ മോശമായ പ്രവർത്തനങ്ങളുടെ പേരിൽ ഞങ്ങളെ പിടികൂടരുതേ; ഞങ്ങളോട് കരുണ കാണിക്കാത്തവരെ ഞങ്ങളുടെ മേൽ അധികാരപ്പെടുത്തരുതേ. സത്യനിഷേധികളുടെയും കപടവിശ്വാസികളുടെയും അക്രമികളുടെയും കൈകൾ ഞങ്ങളിൽ നിന്ന് തടുക്കേണമേ. സൂക്ഷ്മമായ കാരുണ്യങ്ങളുടെ ഉടമയായ നാഥാ, ഞങ്ങൾ ഭയപ്പെടുന്നതിൽ നിന്ന് ഞങ്ങളെ രക്ഷിക്കേണമേ. അല്ലാഹുവേ, സ്വയംപര്യാപ്തനായവനേ, സ്തുത്യർഹനേ, ആരംഭിക്കുന്നവനേ, പുനർസൃഷ്ടിക്കുന്നവനേ, പരമകാരുണികനേ, സ്നേഹവാനേ — നിന്റെ ഹലാലുകൊണ്ട് ഹറാമിൽ നിന്നും, അനുസരണം കൊണ്ട് ധിക്കാരത്തിൽ നിന്നും, നിന്റെ ഔദാര്യം കൊണ്ട് നീയല്ലാത്തവരിൽ നിന്നും ഞങ്ങളെ സ്വയംപര്യാപ്തരാക്കേണമേ. ഞങ്ങളുടെ നാഥാ, ഇഹത്തിലും പരത്തിലും ഞങ്ങൾക്ക് നന്മ നൽകുകയും നരകശിക്ഷയിൽ നിന്ന് ഞങ്ങളെ കാക്കുകയും ചെയ്യേണമേ.',
      reference: 'Maghrib Special Dua',
      hasSharedOpening: true,
      hasSharedClosing: true,
    ),
    PrayerDuaItem(
      id: 'prayer_dua_isha',
      section: PrayerDuaSection.fivePrayers,
      prayerSlot: DailyPrayerSlot.isha,
      titleEn: 'Dua After Isha Prayer',
      titleMl: 'ഇശാഇന് ശേഷമുള്ള ദുആ',
      titleAr: 'دُعَاءُ بَعْدَ صَلَاةِ الْعِشَاءِ',
      arabic:
          'اللَّهُمَّ احْفَظْنَا فِي ظُلْمَةِ اللَّيْلِ كَمَا حَفِظْتَنَا فِي ضَوْءِ النَّهَارِ ۝ وَاصْرِفْ عَنَّا بَلَاءَ اللَّيْلِ كَمَا صَرَفْتَ عَنَّا بَلَاءَ النَّهَارِ وَاحْشُرْنَا مَعَ الْأَبْرَارِ ۝ وَاجْعَلْ مُنْقَلَبَنَا إِلَى دَارِ الْقَرَارِ ۝ وَنَجِّنَا مِنَ النَّارِ ۝ بِحَقِّ النَّبِيِّ الْمُصْطَفَى الْمُخْتَارِ ۝ وَاعْفُ عَنَّا يَا غَفَّارُ ۝',
      translationEn:
          'O Allah, protect us in the darkness of the night just as You protected us in the light of the day, and turn away from us the calamities of the night just as You turned away from us the calamities of the day. Gather us with the righteous, make our final destination the abode of peace and permanence (Paradise), and save us from the Fire, by the honor of the Chosen, Selected Prophet (peace and blessings be upon him). And pardon us, O Oft-Forgiving.',
      translationMl:
          'അല്ലാഹുവേ, പകലിന്റെ വെളിച്ചത്തിൽ ഞങ്ങളെ നീ സംരക്ഷിച്ചതുപോലെ രാത്രിയുടെ ഇരുട്ടിലും ഞങ്ങളെ സംരക്ഷിക്കേണമേ. പകലിന്റെ വിപത്തുകൾ ഞങ്ങളിൽ നിന്ന് നീ തിരിച്ചുവിട്ടതുപോലെ രാത്രിയുടെ വിപത്തുകളും ഞങ്ങളിൽ നിന്ന് തിരിച്ചുവിടേണമേ. സജ്ജനങ്ങളോടൊപ്പം ഞങ്ങളെ ഒരുമിച്ചുകൂട്ടേണമേ. ഞങ്ങളുടെ മടക്കസ്ഥാനം ശാശ്വതമായ സ്വർഗ്ഗലോകമാക്കേണമേ; നരകത്തിൽ നിന്ന് ഞങ്ങളെ രക്ഷിക്കേണമേ. തിരഞ്ഞെടുക്കപ്പെട്ട മുഹമ്മദ് നബി(സ)യുടെ ഹഖ് കൊണ്ട് ഞങ്ങൾക്ക് മാപ്പുതരേണമേ, ഏറെ പൊറുക്കുന്നവനായ നാഥാ.',
      reference: 'Isha Special Dua',
      hasSharedOpening: true,
      hasSharedClosing: true,
    ),
  ];

  static List<PrayerDuaItem> itemsForSection(PrayerDuaSection section) {
    switch (section) {
      case PrayerDuaSection.insideSalah:
        return insideSalahItems;
      case PrayerDuaSection.afterSalah:
        return afterSalahItems;
      case PrayerDuaSection.generalDua:
        return generalDuaItems;
      case PrayerDuaSection.fivePrayers:
        return fiveDailyPrayerItems;
    }
  }

  static List<PrayerDuaItem> get allItems => [
        ...insideSalahItems,
        ...afterSalahItems,
        ...generalDuaItems,
        ...fiveDailyPrayerItems,
      ];

  static String sectionTitle(PrayerDuaSection section, String lang) {
    switch (section) {
      case PrayerDuaSection.insideSalah:
        if (lang == 'ml') return 'നിസ്കാരത്തിൽ';
        if (lang == 'ar') return 'داخل الصلاة';
        return 'Inside Salah';
      case PrayerDuaSection.afterSalah:
        if (lang == 'ml') return 'നിസ്കാര ശേഷം';
        if (lang == 'ar') return 'أذكار بعد الصلاة';
        return 'After Salah';
      case PrayerDuaSection.generalDua:
        if (lang == 'ml') return 'പൊതുവായ ദുആ';
        if (lang == 'ar') return 'الدعاء العام';
        return 'General Dua';
      case PrayerDuaSection.fivePrayers:
        if (lang == 'ml') return '5 നേരത്തെ ദുആ';
        if (lang == 'ar') return 'أدعية الصلوات الخمس';
        return '5 Prayers';
    }
  }

  static String sectionArabicTitle(PrayerDuaSection section) {
    switch (section) {
      case PrayerDuaSection.insideSalah:
        return 'أَدْعِيَةُ دَاخِلِ الصَّلَاةِ';
      case PrayerDuaSection.afterSalah:
        return 'الأَذْكَارُ بَعْدَ الصَّلَاةِ';
      case PrayerDuaSection.generalDua:
        return 'الدُّعَاءُ الْعَامُّ';
      case PrayerDuaSection.fivePrayers:
        return 'أَدْعِيَةُ الصَّلَوَاتِ الْخَمْسِ';
    }
  }

  static String prayerShortLabel(DailyPrayerSlot slot, String lang) {
    switch (slot) {
      case DailyPrayerSlot.subh:
        if (lang == 'ml') return 'സുബ്ഹ്';
        if (lang == 'ar') return 'الصبح';
        return 'Subh';
      case DailyPrayerSlot.dhuhr:
        if (lang == 'ml') return 'ളുഹ്ർ';
        if (lang == 'ar') return 'الظهر';
        return 'Dhuhr';
      case DailyPrayerSlot.asr:
        if (lang == 'ml') return 'അസ്വർ';
        if (lang == 'ar') return 'العصر';
        return 'Asr';
      case DailyPrayerSlot.maghrib:
        if (lang == 'ml') return 'മഗ്‌രിബ്';
        if (lang == 'ar') return 'المغرب';
        return 'Maghrib';
      case DailyPrayerSlot.isha:
        if (lang == 'ml') return 'ഇശാഅ്';
        if (lang == 'ar') return 'العشاء';
        return 'Isha';
    }
  }

  static String exportPlainText({
    required List<PrayerDuaItem> items,
    required String heading,
    required String lang,
    required bool includeCommon,
    required bool includeMeaning,
  }) {
    final buf = StringBuffer();
    buf.writeln(heading);
    buf.writeln('════════════════════');
    for (int i = 0; i < items.length; i++) {
      if (i > 0) {
        buf.writeln();
        buf.writeln('────────────────────');
      }
      buf.writeln();
      buf.writeln(items[i].toPlainText(
        lang: lang,
        includeCommon: includeCommon,
        includeMeaning: includeMeaning,
      ));
    }
    return buf.toString().trim();
  }
}
