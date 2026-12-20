import 'package:flutter/material.dart';

import '../core/l10n/app_strings.dart';
import '../data/adhkar_data.dart';
import '../data/asmaul_husna_data.dart';
import '../data/haddad_data.dart';
import '../data/majlisunnoor_baith_data.dart';
import '../data/majlisunnoor_data.dart';
import '../models/adhkar_tasbih_model.dart';
import '../models/deep_search_models.dart';
import '../models/ibadah_models.dart';
import '../models/surah_model.dart';
import '../screens/adhkar_tasbih_views.dart';
import '../screens/ibadah_guide_screen.dart';
import 'deep_search_tajweed_indexer.dart';
import 'ibadah_data_service.dart';
import 'quran_api_service.dart';

class IbadahSearchBundles {
  final NiyyahBundle? niyyah;
  final SalahGuideBundle? salah;
  final SunnahAndSurahsBundle? rawatib;
  final MayyithGuideBundle? mayyith;

  const IbadahSearchBundles({
    this.niyyah,
    this.salah,
    this.rawatib,
    this.mayyith,
  });

  static Future<IbadahSearchBundles> loadAll() async {
    final results = await Future.wait<Object?>([
      IbadahDataService.instance
          .loadNiyyah()
          .then<Object?>((v) => v, onError: (_) => null),
      IbadahDataService.instance
          .loadSalahGuide()
          .then<Object?>((v) => v, onError: (_) => null),
      IbadahDataService.instance
          .loadSunnahAndSurahs()
          .then<Object?>((v) => v, onError: (_) => null),
      IbadahDataService.instance
          .loadMayyithGuide()
          .then<Object?>((v) => v, onError: (_) => null),
    ]);
    return IbadahSearchBundles(
      niyyah: results[0] as NiyyahBundle?,
      salah: results[1] as SalahGuideBundle?,
      rawatib: results[2] as SunnahAndSurahsBundle?,
      mayyith: results[3] as MayyithGuideBundle?,
    );
  }
}

class DeepSearchToolItem {
  final String featureId;
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final List<String> keywords;
  final DeepSearchCategory category;

  const DeepSearchToolItem({
    required this.featureId,
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.keywords,
    required this.category,
  });
}

class DeepSearchService {
  const DeepSearchService._();

  static const Map<String, ({int surah, int ayah, String titleEn, String titleMl, String titleAr})>
      _famousVerseAliases = {
    'ayatul kursi': (
      surah: 2,
      ayah: 255,
      titleEn: 'Ayatul Kursi',
      titleMl: 'ആയത്തുൽ കുർസി',
      titleAr: 'آيَةُ الْكُرْسِيِّ',
    ),
    'ayat al kursi': (
      surah: 2,
      ayah: 255,
      titleEn: 'Ayatul Kursi',
      titleMl: 'ആയത്തുൽ കുർസി',
      titleAr: 'آيَةُ الْكُرْسِيِّ',
    ),
    'kursi': (
      surah: 2,
      ayah: 255,
      titleEn: 'Ayatul Kursi',
      titleMl: 'ആയത്തുൽ കുർസി',
      titleAr: 'آيَةُ الْكُرْسِيِّ',
    ),
    'ആയത്തുൽ കുർസി': (
      surah: 2,
      ayah: 255,
      titleEn: 'Ayatul Kursi',
      titleMl: 'ആയത്തുൽ കുർസി',
      titleAr: 'آيَةُ الْكُرْسِيِّ',
    ),
    'اية الكرسي': (
      surah: 2,
      ayah: 255,
      titleEn: 'Ayatul Kursi',
      titleMl: 'ആയത്തുൽ കുർസി',
      titleAr: 'آيَةُ الْكُرْسِيِّ',
    ),
    'amanar rasul': (
      surah: 2,
      ayah: 285,
      titleEn: 'Amanar-Rasul (Last 2 Ayahs of Al-Baqarah)',
      titleMl: 'ആമനർ റസൂൽ (അൽ-ബഖറ അവസാന 2 ആയത്തുകൾ)',
      titleAr: 'آمَنَ الرَّسُولُ',
    ),
    'amanarrasul': (
      surah: 2,
      ayah: 285,
      titleEn: 'Amanar-Rasul',
      titleMl: 'ആമനർ റസൂൽ',
      titleAr: 'آمَنَ الرَّسُولُ',
    ),
    'ആമനർ റസൂൽ': (
      surah: 2,
      ayah: 285,
      titleEn: 'Amanar-Rasul',
      titleMl: 'ആമനർ റസൂൽ',
      titleAr: 'آمَنَ الرَّسُولُ',
    ),
    'rabbana atina': (
      surah: 2,
      ayah: 201,
      titleEn: 'Rabbana Atina Fid-Dunya',
      titleMl: 'റബ്ബനാ ആതിനാ ഫിദ്ദുൻയാ',
      titleAr: 'رَبَّنَا آتِنَا فِي الدُّنْيَا',
    ),
    'റബ്ബനാ ആതിനാ': (
      surah: 2,
      ayah: 201,
      titleEn: 'Rabbana Atina Fid-Dunya',
      titleMl: 'റബ്ബനാ ആതിനാ ഫിദ്ദുൻയാ',
      titleAr: 'رَبَّنَا آتِنَا فِي الدُّنْيَا',
    ),
    'ayat an noor': (
      surah: 24,
      ayah: 35,
      titleEn: 'Ayat an-Noor (Verse of Light)',
      titleMl: 'ആയത്തുൻ നൂർ',
      titleAr: 'آيَةُ النُّورِ',
    ),
    'dua yunus': (
      surah: 21,
      ayah: 87,
      titleEn: 'Dua of Prophet Yunus (AS)',
      titleMl: 'യൂനുസ് നബി (അ) യുടെ പ്രാർത്ഥന',
      titleAr: 'لَا إِلَٰهَ إِلَّا أَنتَ سُبْحَانَكَ',
    ),
    'hasbunallah': (
      surah: 3,
      ayah: 173,
      titleEn: 'Hasbunallahu Wa Ni‘mal Wakeel',
      titleMl: 'ഹസ്ബുനല്ലാഹു വ നിഅ്മൽ വകീൽ',
      titleAr: 'حَسْبُنَا اللَّهُ وَنِعْمَ الْوَكِيلُ',
    ),
  };

  static String normalizeAsciiDigits(String input) {
    const ar = '٠١٢٣٤٥٦٧٨٩';
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    final buf = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      final idxAr = ar.indexOf(ch);
      if (idxAr >= 0) {
        buf.write(idxAr);
        continue;
      }
      final idxFa = fa.indexOf(ch);
      if (idxFa >= 0) {
        buf.write(idxFa);
        continue;
      }
      buf.write(ch);
    }
    return buf.toString();
  }

  static String _normalizeSurahName(String s) {
    return QuranApiService.normalizeArabicSearch(s)
        .toLowerCase()
        .replaceAll(RegExp(r'\bsurah\b|\bsura\b|سورة'), '')
        .replaceAll(RegExp(r"^(al-|ash-|as-|ar-|an-|at-|ad-|az-)"), '')
        .replaceAll(RegExp(r"['`’\-_\s]+"), '');
  }

  static ({SurahSummary surah, int ayahNumber})? parseAyahReference(
    String rawQuery,
    List<SurahSummary> surahs,
  ) {
    if (surahs.isEmpty) return null;
    final cleaned = normalizeAsciiDigits(rawQuery).trim();
    if (cleaned.isEmpty) return null;

    // 1. Numeric "2:255" / "2.255" / "2/255" / "2 255"
    final numMatch = RegExp(r'^(\d{1,3})\s*[:./\s]\s*(\d{1,3})$')
        .firstMatch(cleaned);
    if (numMatch != null) {
      final surahNo = int.tryParse(numMatch.group(1)!) ?? 0;
      final ayahNo = int.tryParse(numMatch.group(2)!) ?? 0;
      if (surahNo >= 1 && surahNo <= 114 && ayahNo >= 1) {
        final surah = surahs.firstWhere(
          (s) => s.number == surahNo,
          orElse: () => surahs.first,
        );
        if (surah.number == surahNo) {
          final clampedAyah = ayahNo.clamp(1, surah.numberOfAyahs);
          return (surah: surah, ayahNumber: clampedAyah);
        }
      }
    }

    // 2. Named "<surahName> <ayahNumber>" or "<surahName>:<ayahNumber>"
    final nameMatch = RegExp(r'^(.+?)\s*[:/\s]\s*(\d{1,3})$').firstMatch(cleaned);
    if (nameMatch != null) {
      final namePart = nameMatch.group(1)!.trim();
      final ayahNo = int.tryParse(nameMatch.group(2)!) ?? 0;
      final normTarget = _normalizeSurahName(namePart);
      if (normTarget.length >= 2 && ayahNo >= 1) {
        for (final s in surahs) {
          final nEn = _normalizeSurahName(s.englishName);
          final nTr = _normalizeSurahName(s.englishNameTranslation);
          final nAr = _normalizeSurahName(s.nameArabic);
          if (nEn == normTarget ||
              nTr == normTarget ||
              nAr == normTarget ||
              nEn.contains(normTarget) ||
              nTr.contains(normTarget) ||
              (nAr.isNotEmpty && nAr.contains(normTarget))) {
            final clampedAyah = ayahNo.clamp(1, s.numberOfAyahs);
            return (surah: s, ayahNumber: clampedAyah);
          }
        }
      }
    }

    return null;
  }

  static List<DeepSearchResult> searchLocal({
    required String rawQuery,
    required AppStrings strings,
    required String appLanguage,
    required String headingLang,
    required String expLang,
    required bool isDark,
    required List<SurahSummary> surahs,
    required IbadahSearchBundles ibadah,
    required List<TasbihPreset> tasbihPresets,
    required List<DeepSearchToolItem> tools,
    List<QuranAyahSearchHit> cachedAyahHits = const [],
    List<QuranAyahSearchHit> onlineAyahHits = const [],
  }) {
    final trimmed = normalizeAsciiDigits(rawQuery).trim();
    if (trimmed.isEmpty) {
      return [
        for (final t in tools)
          DeepSearchResult(
            id: 'tool_${t.featureId}',
            category: t.category,
            title: t.title,
            breadcrumb: t.subtitle,
            icon: t.icon,
            accent: t.accent,
            score: 50,
            isDirectJump: false,
            target: DeepFeatureActionTarget(t.featureId),
          ),
      ];
    }

    final lowerQuery = trimmed.toLowerCase();
    final isArabicQuery = RegExp(r'[\u0600-\u06FF]').hasMatch(trimmed);
    final normArQuery =
        isArabicQuery ? QuranApiService.normalizeArabicSearch(trimmed) : '';
    final listLang = contentLangFor(appLanguage);
    final results = <DeepSearchResult>[];

    bool matches(String? text) {
      if (text == null || text.isEmpty) return false;
      if (text.toLowerCase().contains(lowerQuery)) return true;
      if (isArabicQuery &&
          normArQuery.isNotEmpty &&
          QuranApiService.normalizeArabicSearch(text).contains(normArQuery)) {
        return true;
      }
      return false;
    }

    int scoreText(String? primary, [List<String?> extra = const []]) {
      final p = (primary ?? '').trim().toLowerCase();
      if (p == lowerQuery) return 100;
      if (p.startsWith(lowerQuery)) return 90;
      if (matches(primary)) return 82;
      for (final e in extra) {
        if (matches(e)) return 68;
      }
      return 0;
    }

    // -------------------------------------------------------------------------
    // 1. QURAN: Direct Surah:Ayah Reference Jump & Famous Verse Aliases
    // -------------------------------------------------------------------------
    final ref = parseAyahReference(trimmed, surahs);
    if (ref != null) {
      results.add(
        DeepSearchResult(
          id: 'ayah_ref_${ref.surah.number}_${ref.ayahNumber}',
          category: DeepSearchCategory.quran,
          title:
              '${ref.surah.number}. ${ref.surah.englishName} · ${strings.ayahLabel} ${ref.ayahNumber}',
          arabicPreview: ref.surah.nameArabic,
          breadcrumb:
              '${strings.surahTabLabel} › ${ref.surah.englishName} › ${strings.ayahLabel} ${ref.ayahNumber}/${ref.surah.numberOfAyahs}',
          snippet: expLang == 'ml'
              ? 'നേരിട്ട് ഈ ആയത്തിലേക്ക് തുറക്കുക'
              : 'Jump directly to this Ayah',
          icon: Icons.bolt_rounded,
          accent: const Color(0xFF0B7A43),
          score: 140,
          target: DeepAyahTarget(ref.surah.number, ref.ayahNumber),
        ),
      );
    }

    for (final entry in _famousVerseAliases.entries) {
      if (entry.key.contains(lowerQuery) ||
          (normArQuery.isNotEmpty &&
              QuranApiService.normalizeArabicSearch(entry.key)
                  .contains(normArQuery))) {
        final v = entry.value;
        results.add(
          DeepSearchResult(
            id: 'ayah_alias_${v.surah}_${v.ayah}',
            category: DeepSearchCategory.quran,
            title: expLang == 'ml' ? v.titleMl : v.titleEn,
            arabicPreview: v.titleAr,
            breadcrumb:
                '${strings.surahTabLabel} ${v.surah}:${v.ayah}',
            snippet: expLang == 'ml'
                ? 'പ്രശസ്ത ഖുർആൻ ആയത്ത് · ${v.surah}:${v.ayah}'
                : 'Notable Quran Ayah · ${v.surah}:${v.ayah}',
            icon: Icons.auto_awesome_rounded,
            accent: const Color(0xFF0B7A43),
            score: 120,
            target: DeepAyahTarget(v.surah, v.ayah),
          ),
        );
      }
    }

    // Surahs
    for (final s in surahs) {
      final sc = scoreText(
        s.englishName,
        [
          s.number.toString(),
          s.englishNameTranslation,
          s.nameArabic,
          _normalizeSurahName(s.englishName),
        ],
      );
      if (sc > 0) {
        results.add(
          DeepSearchResult(
            id: 'surah_${s.number}',
            category: DeepSearchCategory.quran,
            title: '${s.number}. ${s.englishName}',
            arabicPreview: s.nameArabic,
            breadcrumb:
                '${strings.surahTabLabel} · ${s.numberOfAyahs} ${strings.ayahsLabel}',
            snippet: s.englishNameTranslation,
            icon: Icons.menu_book_rounded,
            accent: const Color(0xFF0B7A43),
            score: s.number.toString() == lowerQuery ? 115 : sc,
            target: DeepSurahTarget(s.number),
          ),
        );
      }
    }

    // Cached + Online Ayahs (deduplicated by surah:ayah)
    final seenAyahKeys = <String>{
      if (ref != null) '${ref.surah.number}:${ref.ayahNumber}',
    };
    void addAyahHit(QuranAyahSearchHit hit, int baseScore) {
      final key = '${hit.surahNumber}:${hit.ayahNumber}';
      if (!seenAyahKeys.add(key)) return;
      results.add(
        DeepSearchResult(
          id: 'ayah_hit_$key',
          category: DeepSearchCategory.quran,
          title:
              '${hit.surahNumber}:${hit.ayahNumber} · ${hit.surahEnglishName}',
          arabicPreview: hit.editionCode == 'ar' ? null : hit.surahArabicName,
          breadcrumb:
              '${strings.surahTabLabel} › ${hit.surahEnglishName} · ${strings.ayahLabel} ${hit.ayahNumber}',
          snippet: hit.snippet,
          icon: Icons.format_quote_rounded,
          accent: const Color(0xFF0F766E),
          score: baseScore,
          target: DeepAyahTarget(hit.surahNumber, hit.ayahNumber),
        ),
      );
    }

    for (final hit in cachedAyahHits) {
      addAyahHit(hit, 94);
    }
    for (final hit in onlineAyahHits) {
      addAyahHit(hit, 86);
    }

    // -------------------------------------------------------------------------
    // 2. SALAH & IBADAH GUIDE (Niyyah, Shart, Arkan, Steps, Rawatib, Mayyith)
    // -------------------------------------------------------------------------
    final hStrings = AppStrings(headingLang);
    _indexNiyyah(ibadah.niyyah, matches, headingLang, expLang, hStrings, strings, results);
    _indexSalah(ibadah.salah, matches, headingLang, expLang, hStrings, strings, results);
    _indexRawatib(ibadah.rawatib, matches, headingLang, expLang, hStrings, strings, results);
    _indexMayyith(ibadah.mayyith, matches, headingLang, expLang, hStrings, strings, results);

    // -------------------------------------------------------------------------
    // 3. ADHKAR & DUAS (Full Catalog, direct FocusedEntry landing)
    // -------------------------------------------------------------------------
    for (final d in AdhkarCatalog.entries) {
      final sc = scoreText(
        d.titleFor(listLang),
        [
          d.titleEn,
          d.titleMl,
          d.arabic,
          d.translationEn,
          d.translationMl,
          d.reference,
          AdhkarDuasView.categoryLabel(d.category, strings),
        ],
      );
      if (sc > 0) {
        final catLabel = AdhkarDuasView.categoryLabel(d.category, strings);
        final sectionLabel =
            d.kind == 'dua' ? strings.actionDuas : strings.actionDhikrs;
        results.add(
          DeepSearchResult(
            id: 'adhkar_${d.id}',
            category: DeepSearchCategory.adhkar,
            title: d.titleFor(listLang),
            arabicPreview: d.arabic.length > 68
                ? '${d.arabic.substring(0, 66)}…'
                : d.arabic,
            breadcrumb: '$sectionLabel › $catLabel · ${d.reference}',
            snippet: d.translationFor(expLang),
            icon: d.kind == 'dua'
                ? Icons.volunteer_activism_rounded
                : Icons.auto_stories_rounded,
            accent: const Color(0xFF0B7A43),
            score: sc + 2,
            target: DeepAdhkarTarget(
              kind: d.kind,
              categoryKey: d.category,
              entryId: d.id,
            ),
          ),
        );
      }
    }

    // -------------------------------------------------------------------------
    // 3B. MAJLISUNNOOR (Surahs, Duas, Badriyyeen Baith & Surah Yaseen)
    // -------------------------------------------------------------------------
    _indexMajlisunnoor(matches, expLang, strings, results);

    // -------------------------------------------------------------------------
    // 3C. RATIB AL-HADDAD (Quran Passages, 18 Dhikrs, Dedications, Dua, Baiths)
    // -------------------------------------------------------------------------
    _indexHaddad(matches, expLang, strings, results);

    // -------------------------------------------------------------------------
    // 4. TAJWEED & MAKHARIJ
    // -------------------------------------------------------------------------
    results.addAll(
      DeepSearchTajweedIndexer.search(
        lowerQuery: lowerQuery,
        normArQuery: normArQuery,
        isArabicQuery: isArabicQuery,
        strings: strings,
        expLang: expLang,
        isDark: isDark,
      ),
    );

    // -------------------------------------------------------------------------
    // 5. 99 NAMES, TASBIH PRESETS & TOOLS
    // -------------------------------------------------------------------------
    for (final n in AsmaulHusnaCatalog.names) {
      final sc = scoreText(
        n.transliteration,
        [
          n.number.toString(),
          n.arabic,
          n.englishMeaning,
          n.malayalamMeaning,
          n.arabicMeaning,
          n.reflectionEn,
          n.reflectionMl,
        ],
      );
      if (sc > 0) {
        results.add(
          DeepSearchResult(
            id: 'name99_${n.number}',
            category: DeepSearchCategory.namesAndTools,
            title: '${n.number}. ${n.transliteration}',
            arabicPreview: n.arabic,
            breadcrumb:
                '${strings.names99Title} › ${expLang == 'ml' ? n.malayalamMeaning : n.englishMeaning}',
            snippet: expLang == 'ml' ? n.reflectionMl : n.reflectionEn,
            icon: Icons.auto_awesome_rounded,
            accent: const Color(0xFF8E24AA),
            score: n.number.toString() == lowerQuery ? 98 : sc,
            target: DeepAsmaulHusnaTarget(n.number),
          ),
        );
      }
    }

    for (final preset in tasbihPresets) {
      final sc = scoreText(
        preset.titleFor(listLang),
        [preset.titleEn, preset.titleMl, preset.arabic],
      );
      if (sc > 0) {
        results.add(
          DeepSearchResult(
            id: 'tasbih_${preset.id}',
            category: DeepSearchCategory.namesAndTools,
            title: preset.titleFor(listLang),
            arabicPreview: preset.arabic,
            breadcrumb:
                '${strings.tasbihTitle} · ${strings.targetLabel}: ${preset.defaultTarget}',
            icon: Icons.touch_app_rounded,
            accent: const Color(0xFF0277BD),
            score: sc,
            target: DeepTasbihTarget(preset.id),
          ),
        );
      }
    }

    for (final t in tools) {
      final sc = scoreText(t.title, [t.subtitle, ...t.keywords]);
      if (sc > 0) {
        results.add(
          DeepSearchResult(
            id: 'tool_${t.featureId}',
            category: t.category,
            title: t.title,
            breadcrumb: t.subtitle,
            icon: t.icon,
            accent: t.accent,
            score: sc - 4,
            isDirectJump: false,
            target: DeepFeatureActionTarget(t.featureId),
          ),
        );
      }
    }

    // Sort highest score first; deduplicate exact IDs
    final dedup = <String, DeepSearchResult>{};
    for (final r in results) {
      final existing = dedup[r.id];
      if (existing == null || r.score > existing.score) {
        dedup[r.id] = r;
      }
    }
    final sorted = dedup.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return sorted;
  }

  static void _indexNiyyah(
    NiyyahBundle? bundle,
    bool Function(String?) matches,
    String headingLang,
    String expLang,
    AppStrings hStrings,
    AppStrings strings,
    List<DeepSearchResult> out,
  ) {
    if (bundle == null) return;
    int idx = 0;

    for (final fard in bundle.fardPrayers) {
      final itemIdx = idx++;
      final hitFields = [
        fard.titleEn,
        fard.titleMl,
        fard.titleAr,
        for (final v in fard.variants) ...[
          v.labelEn,
          v.labelMl,
          v.arabic,
          v.transliterationMl,
          v.meaningEn,
          v.meaningMl,
        ],
      ];
      if (hitFields.any(matches)) {
        final v = fard.variants.isNotEmpty ? fard.variants.first : null;
        out.add(
          DeepSearchResult(
            id: 'ib_niyyah_f_${fard.id}',
            category: DeepSearchCategory.ibadah,
            title: fard.titleFor(headingLang),
            arabicPreview: v?.arabic,
            breadcrumb:
                '${strings.actionSalahGuide} › ${hStrings.actionNiyyah} › ${hStrings.fardBadgeLabel}',
            snippet: v?.meaningFor(expLang),
            icon: Icons.record_voice_over_rounded,
            accent: const Color(0xFF047857),
            score: (matches(fard.titleEn) || matches(fard.titleMl)) ? 90 : 72,
            target: DeepIbadahTarget(
              section: IbadahSection.niyyah,
              itemIndex: itemIdx,
              anchorId: 'niyyah_${fard.id}',
            ),
          ),
        );
      }
    }

    void addSunnahList(List<SunnahNiyyahItem> list, bool isOther) {
      for (final s in list) {
        final itemIdx = idx++;
        final hitFields = [
          s.titleEn,
          s.titleMl,
          s.titleAr,
          s.noteEn,
          s.noteMl,
          s.arabic,
          s.transliterationMl,
          s.meaningEn,
          s.meaningMl,
          ...s.pointsEn,
          ...s.pointsMl,
        ];
        if (hitFields.any(matches)) {
          out.add(
            DeepSearchResult(
              id: 'ib_niyyah_s_${s.id}',
              category: DeepSearchCategory.ibadah,
              title: s.titleFor(headingLang),
              arabicPreview: s.arabic,
              breadcrumb:
                  '${strings.actionSalahGuide} › ${hStrings.actionNiyyah} › ${isOther ? hStrings.otherNiyyahsBadgeLabel : hStrings.sunnahBadgeLabel}',
              snippet: s.meaningFor(expLang).isNotEmpty
                  ? s.meaningFor(expLang)
                  : s.noteFor(expLang),
              icon: Icons.record_voice_over_rounded,
              accent: const Color(0xFF047857),
              score: (matches(s.titleEn) || matches(s.titleMl)) ? 88 : 70,
              target: DeepIbadahTarget(
                section: IbadahSection.niyyah,
                itemIndex: itemIdx,
                anchorId: 'niyyah_${s.id}',
              ),
            ),
          );
        }
      }
    }

    addSunnahList(bundle.sunnahPrayers, false);
    addSunnahList(bundle.otherNiyyahs, true);
  }

  static void _indexSalah(
    SalahGuideBundle? bundle,
    bool Function(String?) matches,
    String headingLang,
    String expLang,
    AppStrings hStrings,
    AppStrings strings,
    List<DeepSearchResult> out,
  ) {
    if (bundle == null) return;
    int nextIdx = 0;

    // 1. Shart (Conditions)
    if (bundle.conditions.isNotEmpty) {
      final shartIdx = nextIdx++;
      if ([
        hStrings.shartChecklistTitle,
        'shart',
        'conditions',
        'ശർത്ത്',
        'നിബന്ധനകൾ',
      ].any(matches)) {
        out.add(
          DeepSearchResult(
            id: 'ib_salah_shart',
            category: DeepSearchCategory.ibadah,
            title: hStrings.shartChecklistTitle,
            breadcrumb: '${strings.salahHubCardTitle} › Shart',
            snippet: hStrings.shartCountSummary(bundle.conditions.length),
            icon: Icons.checklist_rounded,
            accent: const Color(0xFF0F766E),
            score: 86,
            target: DeepIbadahTarget(
              section: IbadahSection.salah,
              itemIndex: shartIdx,
            ),
          ),
        );
      }

      for (final c in bundle.conditions) {
        if ([c.titleEn, c.titleMl, c.descEn, c.descMl].any(matches)) {
          out.add(
            DeepSearchResult(
              id: 'ib_salah_cond_${c.id}',
              category: DeepSearchCategory.ibadah,
              title: c.titleFor(headingLang),
              breadcrumb:
                  '${strings.salahHubCardTitle} › ${hStrings.shartChecklistTitle}',
              snippet: c.descFor(expLang),
              icon: Icons.check_circle_outline_rounded,
              accent: const Color(0xFF0F766E),
              score: (matches(c.titleEn) || matches(c.titleMl)) ? 85 : 70,
              target: DeepIbadahTarget(
                section: IbadahSection.salah,
                itemIndex: shartIdx,
                anchorId: 'cond_${c.id}',
              ),
            ),
          );
        }
      }
    }

    // 2. Arkan & Qawli Sunnahs
    if (bundle.arkan.isNotEmpty) {
      final arkanIdx = nextIdx++;
      if ([
        hStrings.arkanSectionTitle,
        'arkan',
        'pillars',
        'fard',
        'അർക്കാൻ',
        'ഫർളുകൾ',
      ].any(matches)) {
        out.add(
          DeepSearchResult(
            id: 'ib_salah_arkan',
            category: DeepSearchCategory.ibadah,
            title: hStrings.arkanSectionTitle,
            breadcrumb: '${strings.salahHubCardTitle} › Arkan',
            snippet: hStrings.pillarsCountSummary(
              bundle.arkan.length,
              bundle.arkan.where((r) => r.isQawli).length,
            ),
            icon: Icons.foundation_rounded,
            accent: const Color(0xFF0F766E),
            score: 86,
            target: DeepIbadahTarget(
              section: IbadahSection.salah,
              itemIndex: arkanIdx,
            ),
          ),
        );
      }

      for (final r in bundle.arkan) {
        if ([
          r.titleEn,
          r.titleMl,
          r.typeMl,
          r.typeAr,
          r.arabic,
          r.transliterationMl,
          r.meaningMl,
          r.noteMl,
        ].any(matches)) {
          out.add(
            DeepSearchResult(
              id: 'ib_salah_rukn_${r.order}',
              category: DeepSearchCategory.ibadah,
              title: '${r.order}. ${r.titleFor(headingLang)}',
              arabicPreview: r.arabic,
              breadcrumb:
                  '${strings.salahHubCardTitle} › ${hStrings.arkanSectionTitle}',
              snippet: r.meaningMl ?? r.noteMl,
              icon: r.isQawli
                  ? Icons.record_voice_over_rounded
                  : Icons.foundation_rounded,
              accent: const Color(0xFF0F766E),
              score: (matches(r.titleEn) || matches(r.titleMl)) ? 85 : 70,
              target: DeepIbadahTarget(
                section: IbadahSection.salah,
                itemIndex: arkanIdx,
                anchorId: 'rukn_${r.order}',
              ),
            ),
          );
        }
      }
    }

    // 3. Individual Salah Steps
    for (final step in bundle.steps) {
      final itemIdx = nextIdx++;
      final hitFields = [
        step.titleEn,
        step.titleMl,
        step.postureEn,
        step.postureMl,
        step.noteEn,
        step.noteMl,
        step.arabic,
        step.transliterationMl,
        step.meaningEn,
        step.meaningMl,
      ];
      if (hitFields.any(matches)) {
        out.add(
          DeepSearchResult(
            id: 'ib_salah_step_${step.order}',
            category: DeepSearchCategory.ibadah,
            title: step.titleFor(headingLang),
            arabicPreview: step.arabic,
            breadcrumb:
                '${strings.salahHubCardTitle} › ${step.postureFor(headingLang)}',
            snippet: step.meaningFor(expLang).isNotEmpty
                ? step.meaningFor(expLang)
                : step.noteFor(expLang),
            icon: Icons.accessibility_new_rounded,
            accent: const Color(0xFF0F766E),
            score: (matches(step.titleEn) || matches(step.titleMl)) ? 91 : 75,
            target: DeepIbadahTarget(
              section: IbadahSection.salah,
              itemIndex: itemIdx,
              anchorId: 'step_${step.order}',
            ),
          ),
        );
      }
    }
  }

  static void _indexRawatib(
    SunnahAndSurahsBundle? bundle,
    bool Function(String?) matches,
    String headingLang,
    String expLang,
    AppStrings hStrings,
    AppStrings strings,
    List<DeepSearchResult> out,
  ) {
    if (bundle == null) return;
    int idx = 0;

    for (final g in bundle.rawatib) {
      for (final item in [...g.before, ...g.after]) {
        final itemIdx = idx++;
        if ([
          g.prayerEn,
          g.prayerMl,
          item.timingEn,
          item.timingMl,
          item.noteEn,
          item.noteMl,
          item.arabic,
          item.transliterationMl,
          item.meaningMl,
        ].any(matches)) {
          out.add(
            DeepSearchResult(
              id: 'ib_raw_${g.prayerId}_$itemIdx',
              category: DeepSearchCategory.ibadah,
              title: '${g.prayerFor(headingLang)} — ${item.timingFor(headingLang)}',
              arabicPreview: item.arabic,
              breadcrumb:
                  '${strings.actionSalahGuide} › ${hStrings.actionRawatibSurahs}',
              snippet: '${item.rakaat} ${hStrings.rakaatUnitLabel} · ${item.noteFor(expLang)}',
              icon: Icons.schedule_rounded,
              accent: const Color(0xFFB45309),
              score: (matches(g.prayerEn) ||
                      matches(g.prayerMl) ||
                      matches(item.timingEn) ||
                      matches(item.timingMl))
                  ? 84
                  : 69,
              target: DeepIbadahTarget(
                section: IbadahSection.rawatib,
                itemIndex: itemIdx,
              ),
            ),
          );
        }
      }
    }

    for (final sg in bundle.recommendedSurahs) {
      final itemIdx = idx++;
      final hitFields = [
        sg.occasionEn,
        sg.occasionMl,
        sg.reasonEn,
        sg.reasonMl,
        for (final s in sg.surahs) ...[
          s.nameEn,
          s.nameMl,
          s.nameAr,
          s.rakaahTagEn,
          s.rakaahTagMl,
        ],
      ];
      if (hitFields.any(matches)) {
        out.add(
          DeepSearchResult(
            id: 'ib_recsurah_$itemIdx',
            category: DeepSearchCategory.ibadah,
            title: sg.occasionFor(headingLang),
            breadcrumb:
                '${hStrings.actionRawatibSurahs} › ${hStrings.recommendedSurahsTitle}',
            snippet: sg.reasonFor(expLang),
            icon: Icons.auto_awesome_motion_rounded,
            accent: const Color(0xFFB45309),
            score: (matches(sg.occasionEn) || matches(sg.occasionMl)) ? 85 : 70,
            target: DeepIbadahTarget(
              section: IbadahSection.rawatib,
              itemIndex: itemIdx,
            ),
          ),
        );
      }
    }
  }

  static void _indexMayyith(
    MayyithGuideBundle? bundle,
    bool Function(String?) matches,
    String headingLang,
    String expLang,
    AppStrings hStrings,
    AppStrings strings,
    List<DeepSearchResult> out,
  ) {
    if (bundle == null) return;
    int idx = 0;

    for (final stage in bundle.preparationStages) {
      final itemIdx = idx++;
      String? matchedPointAnchor;
      final pts = stage.pointsFor(expLang);
      for (int pi = 0; pi < stage.pointsEn.length || pi < stage.pointsMl.length; pi++) {
        final pEn = pi < stage.pointsEn.length ? stage.pointsEn[pi] : null;
        final pMl = pi < stage.pointsMl.length ? stage.pointsMl[pi] : null;
        if (matches(pEn) || matches(pMl)) {
          matchedPointAnchor = 'prep_pt_$pi';
          break;
        }
      }

      if (matchedPointAnchor != null ||
          [
            stage.titleEn,
            stage.titleMl,
            stage.arabic,
            stage.transliterationMl,
            stage.meaningMl,
          ].any(matches)) {
        out.add(
          DeepSearchResult(
            id: 'ib_may_prep_${stage.id}',
            category: DeepSearchCategory.ibadah,
            title: stage.titleFor(headingLang),
            arabicPreview: stage.arabic,
            breadcrumb:
                '${hStrings.actionMayyithGuide} › ${hStrings.mayyithPrepTitle}',
            snippet: pts.isNotEmpty ? pts.first : stage.meaningMl,
            icon: Icons.volunteer_activism_rounded,
            accent: const Color(0xFF475569),
            score: (matches(stage.titleEn) || matches(stage.titleMl)) ? 86 : 71,
            target: DeepIbadahTarget(
              section: IbadahSection.mayyith,
              itemIndex: itemIdx,
              anchorId: matchedPointAnchor,
            ),
          ),
        );
      }
    }

    for (final n in bundle.niyyah) {
      final itemIdx = idx++;
      if ([
        n.titleEn,
        n.titleMl,
        n.arabic,
        n.transliterationMl,
        n.meaningEn,
        n.meaningMl,
      ].any(matches)) {
        out.add(
          DeepSearchResult(
            id: 'ib_may_niy_${n.id}',
            category: DeepSearchCategory.ibadah,
            title: n.titleFor(headingLang),
            arabicPreview: n.arabic,
            breadcrumb:
                '${hStrings.actionMayyithGuide} › ${hStrings.mayyithNiyyahTitle}',
            snippet: n.meaningFor(expLang),
            icon: Icons.record_voice_over_rounded,
            accent: const Color(0xFF475569),
            score: (matches(n.titleEn) || matches(n.titleMl)) ? 86 : 71,
            target: DeepIbadahTarget(
              section: IbadahSection.mayyith,
              itemIndex: itemIdx,
            ),
          ),
        );
      }
    }

    for (final tk in bundle.takbirs) {
      final itemIdx = idx++;
      if ([
        tk.titleEn,
        tk.titleMl,
        tk.noteEn,
        tk.noteMl,
        tk.arabic,
        tk.transliterationMl,
        tk.meaningEn,
        tk.meaningMl,
      ].any(matches)) {
        out.add(
          DeepSearchResult(
            id: 'ib_may_tk_${tk.takbirNumber}',
            category: DeepSearchCategory.ibadah,
            title: tk.titleFor(headingLang),
            arabicPreview: tk.arabic,
            breadcrumb:
                '${hStrings.actionMayyithGuide} › ${hStrings.mayyithTakbirsTitle}',
            snippet: tk.meaningFor(expLang),
            icon: Icons.mosque_rounded,
            accent: const Color(0xFFB45309),
            score: (matches(tk.titleEn) || matches(tk.titleMl)) ? 86 : 72,
            target: DeepIbadahTarget(
              section: IbadahSection.mayyith,
              itemIndex: itemIdx,
            ),
          ),
        );
      }
    }

    for (final b in bundle.burialAndTalqeen) {
      final itemIdx = idx++;
      if ([
        b.titleEn,
        b.titleMl,
        b.noteEn,
        b.noteMl,
        b.arabic,
        b.transliterationMl,
        b.meaningMl,
      ].any(matches)) {
        out.add(
          DeepSearchResult(
            id: 'ib_may_bur_${b.id}',
            category: DeepSearchCategory.ibadah,
            title: b.titleFor(headingLang),
            arabicPreview: b.arabic,
            breadcrumb:
                '${hStrings.actionMayyithGuide} › ${hStrings.mayyithBurialTitle}',
            snippet: b.noteFor(expLang).isNotEmpty
                ? b.noteFor(expLang)
                : b.meaningMl,
            icon: Icons.menu_book_rounded,
            accent: const Color(0xFF475569),
            score: (matches(b.titleEn) || matches(b.titleMl)) ? 87 : 72,
            target: DeepIbadahTarget(
              section: IbadahSection.mayyith,
              itemIndex: itemIdx,
            ),
          ),
        );
      }
    }
  }

  static void _indexMajlisunnoor(
    bool Function(String?) matches,
    String expLang,
    AppStrings strings,
    List<DeepSearchResult> out,
  ) {
    final bool bookletHit = [
      'majlisunnoor',
      'majlisul noor',
      'majlis',
      'മജ്‌ലിസുനൂർ',
      'മജ്ലിസുനൂർ',
      'മജ്‌ലിസ്',
      'مجلس النور',
      MajlisunnoorCatalog.bookletTitleArabic,
      'badriyyeen',
      'badriyyath',
      'ബദ്‌രിയ്യീൻ',
      'ബദ്‌രീങ്ങൾ',
      'أسماء البدريين',
    ].any(matches);

    if (bookletHit) {
      out.add(
        DeepSearchResult(
          id: 'majlis_booklet_root',
          category: DeepSearchCategory.adhkar,
          title: strings.majlisunnoorTitle,
          arabicPreview: MajlisunnoorCatalog.bookletTitleArabic,
          breadcrumb:
              '${strings.homeReadingSectionTitle} › ${strings.majlisunnoorTitle}',
          snippet: expLang == 'ml'
              ? 'ഫാതിഹ (٧), ദുആ, ബദ്‌രിയ്യീൻ ബൈത്ത്, സൂറത്ത് യാസീൻ'
              : 'Al-Fatiha (7×), Badriyyeen Baith, Surah Yaseen & Duas',
          icon: Icons.auto_stories_rounded,
          accent: const Color(0xFF047857),
          score: 102,
          target: const DeepMajlisunnoorTarget(),
        ),
      );
    }

    final surahEntries = <({MajlisSurahBlock block, List<String> keywords})>[
      (
        block: MajlisunnoorCatalog.openingFatiha,
        keywords: const [
          'fatiha',
          'fatihah',
          'ഫാതിഹ',
          '7',
          '٧',
          'سورة الفاتحة',
        ],
      ),
      (
        block: MajlisunnoorCatalog.openingIkhlas,
        keywords: const ['ikhlas', 'ഇഖ്ലാസ്', 'ഇഖ്‌ലാസ്', 'سورة الإخلاص'],
      ),
      (
        block: MajlisunnoorCatalog.openingFalaq,
        keywords: const ['falaq', 'ഫലഖ്', 'سورة الفلق'],
      ),
      (
        block: MajlisunnoorCatalog.openingNas,
        keywords: const ['nas', 'നാസ്', 'سورة الناس'],
      ),
      (
        block: MajlisunnoorCatalog.surahYaseen,
        keywords: const ['yaseen', 'yasin', 'യാസീൻ', 'سورة يس', 'يس'],
      ),
      (
        block: MajlisunnoorCatalog.closingIkhlas,
        keywords: const [
          'ikhlas 3',
          'ثلاث مرات',
          'ഇഖ്ലാസ് 3',
          '3 തവണ',
          'سورة الإخلاص',
        ],
      ),
    ];

    for (final entry in surahEntries) {
      final b = entry.block;
      final bool hit = [
        b.titleArabic,
        b.repeatLabelArabic,
        ...entry.keywords,
        for (final a in b.ayahs) a.text,
      ].any(matches);
      if (hit) {
        out.add(
          DeepSearchResult(
            id: 'majlis_sec_${b.id}',
            category: DeepSearchCategory.adhkar,
            title: '${strings.majlisunnoorTitle} · ${b.titleArabic}',
            arabicPreview: b.ayahs.first.text,
            breadcrumb:
                '${strings.majlisunnoorTitle} › ${b.titleArabic}${b.repeatCount > 1 ? ' (${b.repeatCount}×)' : ''}',
            snippet: b.ayahs.map((a) => a.text).take(2).join(' '),
            icon: Icons.menu_book_rounded,
            accent: const Color(0xFF047857),
            score: 84,
            target: DeepMajlisunnoorTarget(anchorId: b.id),
          ),
        );
      }
    }

    for (final dua in [
      MajlisunnoorCatalog.openingDua,
      MajlisunnoorCatalog.closingDua,
    ]) {
      final bool hit = [
        dua.titleArabic,
        dua.text,
        dua.closingCalligraphyArabic,
        'dua',
        'ദുആ',
        'الدعاء',
      ].any(matches);
      if (hit) {
        out.add(
          DeepSearchResult(
            id: 'majlis_${dua.id}',
            category: DeepSearchCategory.adhkar,
            title:
                '${strings.majlisunnoorTitle} · ${dua.id == 'dua_opening' ? (expLang == 'ml' ? 'ആദ്യ ദുആ' : 'Opening Dua') : (expLang == 'ml' ? 'സമാപന ദുആ' : 'Closing Dua')}',
            arabicPreview: dua.text.length > 70
                ? '${dua.text.substring(0, 68)}…'
                : dua.text,
            breadcrumb: '${strings.majlisunnoorTitle} › ${dua.titleArabic}',
            icon: Icons.volunteer_activism_rounded,
            accent: const Color(0xFF0B7A43),
            score: 80,
            target: DeepMajlisunnoorTarget(anchorId: dua.id),
          ),
        );
      }
    }

    for (final stanza in MajlisunnoorBaithCatalog.stanzas) {
      final bool hit = stanza.lines.any(
        (l) => matches(l.right) || matches(l.left),
      );
      if (hit) {
        final firstLine = stanza.lines.first;
        out.add(
          DeepSearchResult(
            id: 'majlis_${stanza.id}',
            category: DeepSearchCategory.adhkar,
            title:
                '${strings.majlisunnoorTitle} · ${expLang == 'ml' ? 'ബൈത്ത്' : 'Baith'} ${stanza.indexNumber}',
            arabicPreview: '${firstLine.right} — ${firstLine.left}',
            breadcrumb: '${strings.majlisunnoorTitle} › أسماء البدريين',
            snippet: stanza.toPlainText(),
            icon: Icons.format_quote_rounded,
            accent: stanza.isRed
                ? const Color(0xFFB91C1C)
                : const Color(0xFF047857),
            score: 79,
            target: DeepMajlisunnoorTarget(anchorId: stanza.id),
          ),
        );
      }
    }
  }

  static void _indexHaddad(
    bool Function(String?) matches,
    String expLang,
    AppStrings strings,
    List<DeepSearchResult> out,
  ) {
    final bool bookletHit = [
      'haddad',
      'ratib',
      'ratib al haddad',
      'rathib',
      'ഹദ്ദാദ്',
      'റാതിബ്',
      'റാതിബുൽ ഹദ്ദാദ്',
      'راتب الحداد',
      'الحداد',
      HaddadCatalog.bookletTitleArabic,
    ].any(matches);

    if (bookletHit) {
      out.add(
        DeepSearchResult(
          id: 'haddad_booklet_root',
          category: DeepSearchCategory.adhkar,
          title: strings.haddadTitle,
          arabicPreview: HaddadCatalog.bookletTitleArabic,
          breadcrumb:
              '${strings.homeReadingSectionTitle} › ${strings.haddadTitle}',
          snippet: expLang == 'ml'
              ? 'ഫാതിഹ, ആയത്തുൽ കുർസി, ١٨ ദിക്റുകൾ, ദുആ & ബൈത്ത്'
              : 'Al-Fatiha, Ayatul Kursi, 18 Dhikrs, Dua & Closing Baiths',
          icon: Icons.auto_stories_outlined,
          accent: const Color(0xFFB45309),
          score: 102,
          target: const DeepHaddadTarget(),
        ),
      );
    }

    final passageMeta = <String, ({String titleEn, String titleMl, List<String> keywords})>{
      'hq_fatiha': (
        titleEn: 'Opening Al-Fatiha',
        titleMl: 'ആരംഭ ഫാതിഹ',
        keywords: const ['fatiha', 'fatihah', 'ഫാതിഹ', 'الفاتحة'],
      ),
      'hq_baqarah_1_5': (
        titleEn: 'Al-Baqarah (1–5)',
        titleMl: 'അൽ-ബഖറ (1–5)',
        keywords: const ['baqarah', 'alif lam meem', 'ബഖറ', 'البقرة', 'الم'],
      ),
      'hq_baqarah_163': (
        titleEn: 'Al-Baqarah (163)',
        titleMl: 'അൽ-ബഖറ (163)',
        keywords: const ['ilahukum ilahun wahid', 'وَإِلَٰهُكُمْ إِلَٰهٌ وَاحِدٌ'],
      ),
      'hq_ayatul_kursi': (
        titleEn: 'Ayatul Kursi',
        titleMl: 'ആയത്തുൽ കുർസി',
        keywords: const ['ayatul kursi', 'kursi', 'ആയത്തുൽ കുർസി', 'آية الكرسي', 'الحي القيوم'],
      ),
      'hq_baqarah_284': (
        titleEn: 'Al-Baqarah (284)',
        titleMl: 'അൽ-ബഖറ (284)',
        keywords: const ['lillahi ma fis samawati', 'لِلَّهِ مَا فِي السَّمَاوَاتِ'],
      ),
      'hq_baqarah_285_286': (
        titleEn: 'Amanar-Rasul (Al-Baqarah 285–286)',
        titleMl: 'ആമനർ റസൂൽ (അൽ-ബഖറ 285–286)',
        keywords: const ['amanar rasul', 'ആമനർ റസൂൽ', 'آمَنَ الرَّسُولُ', 'لَا يُكَلِّفُ اللَّهُ'],
      ),
    };

    for (final p in HaddadCatalog.openingQuranPassages) {
      final meta = passageMeta[p.id];
      final bool hit = [
        p.leadDedication,
        p.arabicText,
        ...?meta?.keywords,
      ].any(matches);
      if (hit) {
        final label = meta == null
            ? strings.haddadTitle
            : (expLang == 'ml' ? meta.titleMl : meta.titleEn);
        out.add(
          DeepSearchResult(
            id: 'haddad_${p.id}',
            category: DeepSearchCategory.adhkar,
            title: '${strings.haddadTitle} · $label',
            arabicPreview: p.arabicText.length > 68
                ? '${p.arabicText.substring(0, 66)}…'
                : p.arabicText,
            breadcrumb: '${strings.haddadTitle} › الفاتحة والقرآن',
            icon: Icons.menu_book_rounded,
            accent: const Color(0xFF047857),
            score: 83,
            target: DeepHaddadTarget(anchorId: p.id),
          ),
        );
      }
    }

    for (final d in HaddadCatalog.dhikrs) {
      final bool hit = [
        d.arabicText,
        d.repeatCount.toString(),
        '${d.repeatCount}x',
        if (d.indexNumber == 6) 'aoodhu bi kalimatillah',
        if (d.indexNumber == 7) 'bismillahilladhi la yadurru',
        if (d.indexNumber == 8) 'radeena billahi rabba',
        if (d.indexNumber == 12) 'ya dhal jalali wal ikram',
        if (d.indexNumber == 17) 'astaghfirullah rabbal baraya',
        if (d.indexNumber == 18) 'fa lam annahu la ilaha illallah',
      ].any(matches);
      if (hit) {
        out.add(
          DeepSearchResult(
            id: 'haddad_${d.id}',
            category: DeepSearchCategory.adhkar,
            title:
                '${strings.haddadTitle} · ${expLang == 'ml' ? 'ദിക്ർ' : 'Dhikr'} ${d.indexNumber} (${d.repeatCount}×)',
            arabicPreview: d.arabicText.length > 68
                ? '${d.arabicText.substring(0, 66)}…'
                : d.arabicText,
            breadcrumb:
                '${strings.haddadTitle} › الأذكار (${HaddadCatalog.toArabicDigits(d.repeatCount)})',
            icon: Icons.touch_app_rounded,
            accent: const Color(0xFFB45309),
            score: 82,
            target: DeepHaddadTarget(anchorId: d.id),
          ),
        );
      }
    }

    if ([
      HaddadCatalog.tahlilAndAhlulBaytBlessing,
      'ahlul bayt',
      'أهل بيته',
      'അഹ്‌ലുബൈത്ത്',
    ].any(matches)) {
      out.add(
        DeepSearchResult(
          id: 'haddad_ahlul_bayt',
          category: DeepSearchCategory.adhkar,
          title:
              '${strings.haddadTitle} · ${expLang == 'ml' ? 'തഹ്‌ലീലും സ്വഹാബത്തിനുള്ള തർളിയത്തും' : 'Tahlil & Ahlul-Bayt Blessing'}',
          arabicPreview: 'لَا إِلَٰهَ إِلَّا اللَّهُ مُحَمَّدٌ رَّسُولُ اللَّهِ ﷺ',
          breadcrumb: '${strings.haddadTitle} › الأذكار',
          icon: Icons.auto_awesome_rounded,
          accent: const Color(0xFF047857),
          score: 80,
          target: const DeepHaddadTarget(anchorId: 'hd_ahlul_bayt'),
        ),
      );
    }

    final muawwidhatEntries = <({String id, MajlisSurahBlock block, List<String> keywords})>[
      (
        id: 'hd_ikhlas_3x',
        block: MajlisunnoorCatalog.closingIkhlas,
        keywords: const ['ikhlas', 'ikhlas 3', 'ഇഖ്‌ലാസ്', 'ഇഖ്ലാസ്', 'سورة الإخلاص', HaddadCatalog.muawwidhatRubricArabic],
      ),
      (
        id: 'hd_falaq',
        block: MajlisunnoorCatalog.closingFalaq,
        keywords: const ['falaq', 'ഫലഖ്', 'سورة الفلق', HaddadCatalog.muawwidhatRubricArabic],
      ),
      (
        id: 'hd_nas',
        block: MajlisunnoorCatalog.closingNas,
        keywords: const ['nas', 'നാസ്', 'سورة الناس', HaddadCatalog.muawwidhatRubricArabic],
      ),
    ];

    for (final entry in muawwidhatEntries) {
      final b = entry.block;
      final bool hit = [
        b.titleArabic,
        ...entry.keywords,
        for (final a in b.ayahs) a.text,
      ].any(matches);
      if (hit) {
        out.add(
          DeepSearchResult(
            id: 'haddad_${entry.id}',
            category: DeepSearchCategory.adhkar,
            title: '${strings.haddadTitle} · ${b.titleArabic}',
            arabicPreview: b.ayahs.first.text,
            breadcrumb:
                '${strings.haddadTitle} › الإخلاص والمعوذات${b.repeatCount > 1 ? ' (${b.repeatCount}×)' : ''}',
            icon: Icons.menu_book_rounded,
            accent: const Color(0xFF7E22CE),
            score: 81,
            target: DeepHaddadTarget(anchorId: entry.id),
          ),
        );
      }
    }

    for (final ded in HaddadCatalog.dedications) {
      final bool hit = [
        ded.text,
        ded.promptArabic,
        'al-faqih al-muqaddam',
        'sufiyyah',
        'imam haddad',
        'ഇമാം ഹദ്ദാദ്',
      ].any(matches);
      if (hit) {
        out.add(
          DeepSearchResult(
            id: 'haddad_${ded.id}',
            category: DeepSearchCategory.adhkar,
            title:
                '${strings.haddadTitle} · ${expLang == 'ml' ? 'ഫാതിഹ സമർപ്പണം' : 'Fatiha Dedication'} ${ded.indexNumber}',
            arabicPreview: ded.text.length > 68
                ? '${ded.text.substring(0, 66)}…'
                : ded.text,
            breadcrumb: '${strings.haddadTitle} › الفواتح',
            icon: Icons.auto_stories_rounded,
            accent: const Color(0xFFB45309),
            score: 79,
            target: DeepHaddadTarget(anchorId: ded.id),
          ),
        );
      }
    }

    if ([
      HaddadCatalog.closingDuaTitleArabic,
      HaddadCatalog.closingDuaBodyArabic,
      'dua',
      'ദുആ',
      'دعاء',
      'بِحَقِّ الْفَاتِحَةِ',
    ].any(matches)) {
      out.add(
        DeepSearchResult(
          id: 'haddad_dua_closing',
          category: DeepSearchCategory.adhkar,
          title:
              '${strings.haddadTitle} · ${expLang == 'ml' ? 'സമാപന ദുആ' : 'Closing Dua'}',
          arabicPreview: 'اَلْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ ۝ حَمْدًا يُوَافِي نِعَمَهُ',
          breadcrumb: '${strings.haddadTitle} › الدعاء والأبيات',
          icon: Icons.volunteer_activism_rounded,
          accent: const Color(0xFF047857),
          score: 82,
          target: const DeepHaddadTarget(anchorId: 'hd_dua_closing'),
        ),
      );
    }

    for (final r in HaddadCatalog.closingDuaRefrains) {
      if (matches(r.arabicText)) {
        out.add(
          DeepSearchResult(
            id: 'haddad_${r.id}',
            category: DeepSearchCategory.adhkar,
            title:
                '${strings.haddadTitle} · ${expLang == 'ml' ? 'ദുആ ആവർത്തനം' : 'Dua Refrain'} (${r.repeatCount}×)',
            arabicPreview: r.arabicText,
            breadcrumb: '${strings.haddadTitle} › الدعاء',
            icon: Icons.touch_app_rounded,
            accent: const Color(0xFFB91C1C),
            score: 80,
            target: DeepHaddadTarget(anchorId: r.id),
          ),
        );
      }
    }

    for (final b in HaddadCatalog.closingBaiths) {
      final bool hit = [
        b.right,
        b.left,
        'baith',
        'ബൈത്ത്',
        'يا عالم السر',
        'يا حي يا قيوم',
      ].any(matches);
      if (hit) {
        out.add(
          DeepSearchResult(
            id: 'haddad_${b.id}',
            category: DeepSearchCategory.adhkar,
            title:
                '${strings.haddadTitle} · ${expLang == 'ml' ? 'ബൈത്ത്' : 'Baith'} ${b.indexNumber} (${b.repeatCount}×)',
            arabicPreview: '${b.right} — ${b.left}',
            breadcrumb: '${strings.haddadTitle} › الأبيات',
            snippet: b.toPlainText(),
            icon: Icons.format_quote_rounded,
            accent: const Color(0xFFB45309),
            score: 80,
            target: DeepHaddadTarget(anchorId: b.id),
          ),
        );
      }
    }

    if ([
      HaddadCatalog.finalSalawat.arabicText,
      'salawat',
      'സ്വലാത്ത്',
      'صلى الله على محمد',
    ].any(matches)) {
      out.add(
        DeepSearchResult(
          id: 'haddad_final_salawat',
          category: DeepSearchCategory.adhkar,
          title:
              '${strings.haddadTitle} · ${expLang == 'ml' ? 'സമാപന സ്വലാത്ത്' : 'Final Salawat'} (${HaddadCatalog.finalSalawat.repeatCount}×)',
          arabicPreview: HaddadCatalog.finalSalawat.arabicText,
          breadcrumb: '${strings.haddadTitle} › صلوات (١٠)',
          icon: Icons.auto_awesome_rounded,
          accent: const Color(0xFF047857),
          score: 81,
          target: const DeepHaddadTarget(anchorId: 'hd_final_salawat'),
        ),
      );
    }
  }
}
