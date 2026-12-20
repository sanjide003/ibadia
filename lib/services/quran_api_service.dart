import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/config/api_config.dart';
import '../models/surah_model.dart';
import 'hive_db.dart';
import 'tajweed_engine.dart';

class QuranApiService {
  static List<SurahSummary>? _memSurahList;
  static final Map<int, ({SurahSummary summary, List<AyahItem> ayahs})>
      _memArabicSurah = {};
  static final Map<String, List<String>> _memSurahTranslations = {};
  static final Map<int, List<JuzAyahEntry>> _memJuzArabic = {};
  static final Map<String, List<String>> _memJuzTranslations = {};
  static final Map<int, Map<String, String>> _memSurahIndoPak = {};
  static final Map<int, Map<String, String>> _memJuzIndoPak = {};

  static final RegExp _trailingInvisibleChars =
      RegExp(r'[\u200E\u200F\u200B\uFEFF]+');

  static const String _bismillahPrefix =
      'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ ';

  static final RegExp _bismillahTaggedPrefix = RegExp(
    r'^بِسْمِ\s+\[[^\]]+\]للَّهِ\s+\[[^\]]+\]\[[^\]]+\]رَّحْمَ\[[^\]]+\]نِ\s+\[[^\]]+\]\[[^\]]+\]رَّح\[[^\]]+\]مِ\s*',
  );

  static const String _surahListCacheKey = 'cache_surah_list_v3';

  String _stripBismillahIfNeeded(
    String rawText, {
    required int surahNumber,
    required int ayahInSurah,
  }) {
    if (surahNumber == 1 || surahNumber == 9 || ayahInSurah != 1) {
      return rawText;
    }
    if (rawText.startsWith(_bismillahPrefix)) {
      return rawText.substring(_bismillahPrefix.length).trim();
    }
    final match = _bismillahTaggedPrefix.matchAsPrefix(rawText);
    if (match != null) {
      return rawText.substring(match.end).trim();
    }
    return rawText;
  }

  Future<Map<String, dynamic>> _getSurahPayloadWithFallback(
    int surahNumber,
  ) async {
    try {
      final uri = Uri.parse(
        '${ApiConfig.quranBaseUrl}/surah/$surahNumber/${ApiConfig.tajweedArabicEdition}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 25));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final data = body['data'];
        if (data is Map && (data['ayahs'] as List?)?.isNotEmpty == true) {
          return {'data': Map<String, dynamic>.from(data), 'isTajweed': true};
        }
      }
    } catch (_) {}

    final uri = Uri.parse(
      '${ApiConfig.quranBaseUrl}/surah/$surahNumber/${ApiConfig.arabicEdition}',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 25));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        'Failed to load Surah $surahNumber (HTTP ${res.statusCode})',
      );
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return {
      'data': Map<String, dynamic>.from(body['data'] as Map),
      'isTajweed': false,
    };
  }

  Future<Map<String, dynamic>> _getJuzPayloadWithFallback(
    int juzNumber,
  ) async {
    try {
      final uri = Uri.parse(
        '${ApiConfig.quranBaseUrl}/juz/$juzNumber/${ApiConfig.tajweedArabicEdition}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 25));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final data = body['data'];
        if (data is Map && (data['ayahs'] as List?)?.isNotEmpty == true) {
          return {'data': Map<String, dynamic>.from(data), 'isTajweed': true};
        }
      }
    } catch (_) {}

    final uri = Uri.parse(
      '${ApiConfig.quranBaseUrl}/juz/$juzNumber/${ApiConfig.arabicEdition}',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 25));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Failed Juz $juzNumber (HTTP ${res.statusCode})');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return {
      'data': Map<String, dynamic>.from(body['data'] as Map),
      'isTajweed': false,
    };
  }

  String _editionForCode(String code) {
    if (code == 'ml') return ApiConfig.malayalamTranslationEdition;
    if (code == 'ar') return ApiConfig.arabicTafsirEdition;
    return ApiConfig.englishTranslationEdition;
  }

  Future<List<SurahSummary>> fetchSurahList() async {
    if (_memSurahList != null && _memSurahList!.isNotEmpty) {
      return _memSurahList!;
    }

    await HiveDb.instance.ensureInitialized();
    final box = HiveDb.instance.quranCacheBox;
    final rawCached = box.get(_surahListCacheKey);
    if (rawCached is String && rawCached.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCached) as List<dynamic>;
        final list = decoded
            .whereType<Map>()
            .map((e) => SurahSummary.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (list.isNotEmpty) {
          _memSurahList = list;
          return list;
        }
      } catch (_) {}
    }

    final uri = Uri.parse('${ApiConfig.quranBaseUrl}/surah');
    final res = await http.get(uri).timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Failed to load Surah list (HTTP ${res.statusCode})');
    }

    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final rawList = (body['data'] as List<dynamic>? ?? const []);
    final surahs = rawList
        .whereType<Map>()
        .map((e) => SurahSummary.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    _memSurahList = surahs;
    await box.put(
      _surahListCacheKey,
      jsonEncode(surahs.map((s) => s.toJson()).toList()),
    );
    return surahs;
  }

  Future<({SurahSummary summary, List<AyahItem> ayahs})> _fetchArabicSurah(
    int surahNumber,
  ) async {
    final mem = _memArabicSurah[surahNumber];
    if (mem != null) return mem;

    await HiveDb.instance.ensureInitialized();
    final box = HiveDb.instance.quranCacheBox;
    final key = 'cache_surah_ar_v4_$surahNumber';
    final rawCached = box.get(key);
    if (rawCached is String && rawCached.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCached) as Map<String, dynamic>;
        final summary = SurahSummary.fromJson(
          Map<String, dynamic>.from(decoded['summary'] as Map),
        );
        final ayahs = (decoded['ayahs'] as List<dynamic>)
            .whereType<Map>()
            .map((e) => AyahItem.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (ayahs.isNotEmpty) {
          final payload = (summary: summary, ayahs: ayahs);
          _memArabicSurah[surahNumber] = payload;
          return payload;
        }
      } catch (_) {}
    }

    final fetched = await _getSurahPayloadWithFallback(surahNumber);
    final d = fetched['data'] as Map<String, dynamic>;
    final isTajweedEdition = fetched['isTajweed'] == true;
    final summary = SurahSummary.fromJson(d);
    final rawAyahs = (d['ayahs'] as List<dynamic>? ?? const []);
    final ayahs = rawAyahs.whereType<Map>().map((raw) {
      final m = Map<String, dynamic>.from(raw);
      final numInSurah = (m['numberInSurah'] as num?)?.toInt() ?? 1;
      final rawText = _stripBismillahIfNeeded(
        (m['text'] ?? '').toString(),
        surahNumber: surahNumber,
        ayahInSurah: numInSurah,
      );
      final cleanText = isTajweedEdition
          ? TajweedEngine.stripMarkup(rawText)
          : rawText;
      return AyahItem(
        numberInSurah: numInSurah,
        globalNumber: (m['number'] as num?)?.toInt() ?? 1,
        arabicText: cleanText,
        tajweedTaggedText: isTajweedEdition ? rawText : null,
        juz: (m['juz'] as num?)?.toInt() ?? 1,
        page: (m['page'] as num?)?.toInt() ?? 1,
      );
    }).toList();

    final payload = (summary: summary, ayahs: ayahs);
    _memArabicSurah[surahNumber] = payload;
    await box.put(
      key,
      jsonEncode({
        'summary': summary.toJson(),
        'ayahs': ayahs.map((a) => a.toJson()).toList(),
      }),
    );
    return payload;
  }

  Future<List<String>> _fetchSurahTranslation(
    int surahNumber,
    String code,
  ) async {
    final memKey = '${surahNumber}_$code';
    final mem = _memSurahTranslations[memKey];
    if (mem != null) return mem;

    await HiveDb.instance.ensureInitialized();
    final box = HiveDb.instance.quranCacheBox;
    final cacheKey = 'cache_surah_tr_v3_${surahNumber}_$code';
    final rawCached = box.get(cacheKey);
    if (rawCached is String && rawCached.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCached) as List<dynamic>;
        final list = decoded.map((e) => e.toString()).toList();
        _memSurahTranslations[memKey] = list;
        return list;
      } catch (_) {}
    }

    try {
      final edition = _editionForCode(code);
      final uri = Uri.parse(
        '${ApiConfig.quranBaseUrl}/surah/$surahNumber/$edition',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 25));
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['data'] as Map<String, dynamic>?;
      final ayahs = (data?['ayahs'] as List<dynamic>? ?? const []);
      final texts = ayahs
          .whereType<Map>()
          .map((a) => (a['text'] ?? '').toString())
          .toList();
      _memSurahTranslations[memKey] = texts;
      await box.put(cacheKey, jsonEncode(texts));
      return texts;
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, String>> _fetchIndoPakSurahMap(int surahNumber) async {
    final mem = _memSurahIndoPak[surahNumber];
    if (mem != null && mem.isNotEmpty) return mem;

    await HiveDb.instance.ensureInitialized();
    final box = HiveDb.instance.quranCacheBox;
    final cacheKey = 'cache_surah_indopak_v1_$surahNumber';
    final rawCached = box.get(cacheKey);
    if (rawCached is String && rawCached.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCached) as Map<String, dynamic>;
        final map = decoded.map((k, v) => MapEntry(k, v.toString()));
        if (map.isNotEmpty) {
          _memSurahIndoPak[surahNumber] = map;
          return map;
        }
      } catch (_) {}
    }

    try {
      final uri = Uri.parse(
        '${ApiConfig.quranComBaseUrl}/quran/verses/indopak?chapter_number=$surahNumber',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 25));
      if (res.statusCode < 200 || res.statusCode >= 300) return const {};
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final verses = (body['verses'] as List<dynamic>? ?? const []);
      final map = <String, String>{};
      for (final item in verses) {
        if (item is! Map) continue;
        final key = (item['verse_key'] ?? '').toString().trim();
        final text = (item['text_indopak'] ?? '')
            .toString()
            .replaceAll(_trailingInvisibleChars, '')
            .trim();
        if (key.isNotEmpty && text.isNotEmpty) {
          map[key] = text;
        }
      }
      if (map.isNotEmpty) {
        _memSurahIndoPak[surahNumber] = map;
        await box.put(cacheKey, jsonEncode(map));
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  Future<SurahDetail> fetchSurahDetail({
    required int surahNumber,
    required List<String> requiredTranslations,
    bool includeIndoPak = false,
  }) async {
    final baseFuture = _fetchArabicSurah(surahNumber);
    final indoPakFuture = includeIndoPak
        ? _fetchIndoPakSurahMap(surahNumber)
        : Future.value(const <String, String>{});

    final translations = <String, List<String>>{};
    final uniqueCodes = requiredTranslations.toSet().toList();
    final translationsFuture = uniqueCodes.isEmpty
        ? Future.value(const <MapEntry<String, List<String>>>[])
        : Future.wait(
            uniqueCodes.map(
              (code) async => MapEntry(
                code,
                await _fetchSurahTranslation(surahNumber, code),
              ),
            ),
          );

    final base = await baseFuture;
    final indoPakMap = await indoPakFuture;
    final translationEntries = await translationsFuture;
    for (final entry in translationEntries) {
      translations[entry.key] = entry.value;
    }

    final ayahs = (includeIndoPak && indoPakMap.isNotEmpty)
        ? base.ayahs.map((a) {
            final indo = indoPakMap['$surahNumber:${a.numberInSurah}'];
            return indo != null && indo.isNotEmpty
                ? a.copyWith(indopakText: indo)
                : a;
          }).toList(growable: false)
        : base.ayahs;

    return SurahDetail(
      summary: base.summary,
      ayahs: ayahs,
      translations: translations,
    );
  }

  Future<List<JuzAyahEntry>> _fetchJuzArabic(int juzNumber) async {
    final mem = _memJuzArabic[juzNumber];
    if (mem != null) return mem;

    await HiveDb.instance.ensureInitialized();
    final box = HiveDb.instance.quranCacheBox;
    final cacheKey = 'cache_juz_ar_v4_$juzNumber';
    final rawCached = box.get(cacheKey);
    if (rawCached is String && rawCached.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCached) as List<dynamic>;
        final list = decoded
            .whereType<Map>()
            .map((e) => JuzAyahEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (list.isNotEmpty) {
          _memJuzArabic[juzNumber] = list;
          return list;
        }
      } catch (_) {}
    }

    final fetched = await _getJuzPayloadWithFallback(juzNumber);
    final data = fetched['data'] as Map<String, dynamic>?;
    final isTajweedEdition = fetched['isTajweed'] == true;
    final rawAyahs = (data?['ayahs'] as List<dynamic>? ?? const []);

    final entries = rawAyahs.whereType<Map>().map((raw) {
      final m = Map<String, dynamic>.from(raw);
      final sMap = Map<String, dynamic>.from((m['surah'] as Map?) ?? {});
      final surah = SurahSummary.fromJson(sMap);
      final numInSurah = (m['numberInSurah'] as num?)?.toInt() ?? 1;
      final rawText = _stripBismillahIfNeeded(
        (m['text'] ?? '').toString(),
        surahNumber: surah.number,
        ayahInSurah: numInSurah,
      );
      final cleanText = isTajweedEdition
          ? TajweedEngine.stripMarkup(rawText)
          : rawText;
      return JuzAyahEntry(
        surah: surah,
        ayah: AyahItem(
          numberInSurah: numInSurah,
          globalNumber: (m['number'] as num?)?.toInt() ?? 1,
          arabicText: cleanText,
          tajweedTaggedText: isTajweedEdition ? rawText : null,
          juz: (m['juz'] as num?)?.toInt() ?? juzNumber,
          page: (m['page'] as num?)?.toInt() ?? 1,
        ),
      );
    }).toList();

    _memJuzArabic[juzNumber] = entries;
    await box.put(
      cacheKey,
      jsonEncode(entries.map((e) => e.toJson()).toList()),
    );
    return entries;
  }

  Future<List<String>> _fetchJuzTranslation(
    int juzNumber,
    String code,
  ) async {
    final memKey = '${juzNumber}_$code';
    final mem = _memJuzTranslations[memKey];
    if (mem != null) return mem;

    await HiveDb.instance.ensureInitialized();
    final box = HiveDb.instance.quranCacheBox;
    final cacheKey = 'cache_juz_tr_v3_${juzNumber}_$code';
    final rawCached = box.get(cacheKey);
    if (rawCached is String && rawCached.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCached) as List<dynamic>;
        final list = decoded.map((e) => e.toString()).toList();
        _memJuzTranslations[memKey] = list;
        return list;
      } catch (_) {}
    }

    try {
      final edition = _editionForCode(code);
      final uri = Uri.parse(
        '${ApiConfig.quranBaseUrl}/juz/$juzNumber/$edition',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 25));
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['data'] as Map<String, dynamic>?;
      final ayahs = (data?['ayahs'] as List<dynamic>? ?? const []);
      final texts = ayahs
          .whereType<Map>()
          .map((a) => (a['text'] ?? '').toString())
          .toList();
      _memJuzTranslations[memKey] = texts;
      await box.put(cacheKey, jsonEncode(texts));
      return texts;
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, String>> _fetchIndoPakJuzMap(int juzNumber) async {
    final mem = _memJuzIndoPak[juzNumber];
    if (mem != null && mem.isNotEmpty) return mem;

    await HiveDb.instance.ensureInitialized();
    final box = HiveDb.instance.quranCacheBox;
    final cacheKey = 'cache_juz_indopak_v1_$juzNumber';
    final rawCached = box.get(cacheKey);
    if (rawCached is String && rawCached.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCached) as Map<String, dynamic>;
        final map = decoded.map((k, v) => MapEntry(k, v.toString()));
        if (map.isNotEmpty) {
          _memJuzIndoPak[juzNumber] = map;
          return map;
        }
      } catch (_) {}
    }

    try {
      final uri = Uri.parse(
        '${ApiConfig.quranComBaseUrl}/quran/verses/indopak?juz_number=$juzNumber',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 25));
      if (res.statusCode < 200 || res.statusCode >= 300) return const {};
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final verses = (body['verses'] as List<dynamic>? ?? const []);
      final map = <String, String>{};
      for (final item in verses) {
        if (item is! Map) continue;
        final key = (item['verse_key'] ?? '').toString().trim();
        final text = (item['text_indopak'] ?? '')
            .toString()
            .replaceAll(_trailingInvisibleChars, '')
            .trim();
        if (key.isNotEmpty && text.isNotEmpty) {
          map[key] = text;
        }
      }
      if (map.isNotEmpty) {
        _memJuzIndoPak[juzNumber] = map;
        await box.put(cacheKey, jsonEncode(map));
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  Future<JuzDetail> fetchJuzDetail({
    required int juzNumber,
    required List<String> requiredTranslations,
    bool includeIndoPak = false,
  }) async {
    final entriesFuture = _fetchJuzArabic(juzNumber);
    final indoPakFuture = includeIndoPak
        ? _fetchIndoPakJuzMap(juzNumber)
        : Future.value(const <String, String>{});

    final translations = <String, List<String>>{};
    final uniqueCodes = requiredTranslations.toSet().toList();
    final translationsFuture = uniqueCodes.isEmpty
        ? Future.value(const <MapEntry<String, List<String>>>[])
        : Future.wait(
            uniqueCodes.map(
              (code) async => MapEntry(
                code,
                await _fetchJuzTranslation(juzNumber, code),
              ),
            ),
          );

    final baseEntries = await entriesFuture;
    final indoPakMap = await indoPakFuture;
    final translationEntries = await translationsFuture;
    for (final entry in translationEntries) {
      translations[entry.key] = entry.value;
    }

    final entries = (includeIndoPak && indoPakMap.isNotEmpty)
        ? baseEntries.map((e) {
            final indo = indoPakMap['${e.surah.number}:${e.ayah.numberInSurah}'];
            if (indo == null || indo.isEmpty) return e;
            return JuzAyahEntry(
              surah: e.surah,
              ayah: e.ayah.copyWith(indopakText: indo),
            );
          }).toList(growable: false)
        : baseEntries;

    return JuzDetail(
      juzNumber: juzNumber,
      entries: entries,
      translations: translations,
    );
  }

  static final RegExp _arabicDiacriticsRe = RegExp(
    r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]',
  );
  static final RegExp _arabicScriptRe = RegExp(r'[\u0600-\u06FF]');
  static final RegExp _malayalamScriptRe = RegExp(r'[\u0D00-\u0D7F]');

  static String normalizeArabicSearch(String input) {
    return input
        .replaceAll(_arabicDiacriticsRe, '')
        .replaceAll('\u0671', '\u0627') // Alef Wasla -> Alef
        .replaceAll('\u0623', '\u0627') // Alef Hamza Above -> Alef
        .replaceAll('\u0625', '\u0627') // Alef Hamza Below -> Alef
        .replaceAll('\u0622', '\u0627') // Alef Madda -> Alef
        .replaceAll('\u0629', '\u0647') // Ta Marbuta -> Ha
        .replaceAll('\u0649', '\u064A') // Alef Maksura -> Ya
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<List<QuranAyahSearchHit>> searchCachedAyahsOffline(
    String rawQuery, {
    List<SurahSummary> surahs = const [],
    int maxResults = 16,
  }) async {
    final trimmed = rawQuery.trim();
    if (trimmed.length < 2) return const [];

    await HiveDb.instance.ensureInitialized();
    final box = HiveDb.instance.quranCacheBox;

    final bool isArabicQuery = _arabicScriptRe.hasMatch(trimmed);
    final String normArQuery =
        isArabicQuery ? normalizeArabicSearch(trimmed) : '';
    final String lowerQuery = trimmed.toLowerCase();

    final surahMap = <int, SurahSummary>{
      for (final s in surahs) s.number: s,
    };

    final hits = <QuranAyahSearchHit>[];
    final seenKeys = <String>{};

    // 1. Scan in-memory / cached Arabic Surahs
    for (int surahNo = 1; surahNo <= 114; surahNo++) {
      if (hits.length >= maxResults) break;

      List<AyahItem>? ayahs = _memArabicSurah[surahNo]?.ayahs;
      SurahSummary? summary =
          _memArabicSurah[surahNo]?.summary ?? surahMap[surahNo];

      if (ayahs == null) {
        final rawCached = box.get('cache_surah_ar_v4_$surahNo');
        if (rawCached is String && rawCached.isNotEmpty) {
          try {
            final decoded = jsonDecode(rawCached) as Map<String, dynamic>;
            summary ??= SurahSummary.fromJson(
              Map<String, dynamic>.from(decoded['summary'] as Map),
            );
            ayahs = (decoded['ayahs'] as List<dynamic>)
                .whereType<Map>()
                .map((e) => AyahItem.fromJson(Map<String, dynamic>.from(e)))
                .toList();
          } catch (_) {}
        }
      }

      if (isArabicQuery && ayahs != null) {
        for (final ayah in ayahs) {
          if (hits.length >= maxResults) break;
          final normAyah = normalizeArabicSearch(ayah.arabicText);
          if (normAyah.contains(normArQuery)) {
            final dedupKey = '$surahNo:${ayah.numberInSurah}';
            if (seenKeys.add(dedupKey)) {
              hits.add(
                QuranAyahSearchHit(
                  surahNumber: surahNo,
                  ayahNumber: ayah.numberInSurah,
                  surahEnglishName:
                      summary?.englishName ?? 'Surah $surahNo',
                  surahArabicName: summary?.nameArabic ?? '',
                  snippet: ayah.arabicText,
                  editionCode: 'ar',
                  isFromCache: true,
                ),
              );
            }
          }
        }
      }

      if (!isArabicQuery) {
        for (final code in const ['ml', 'en']) {
          if (hits.length >= maxResults) break;
          List<String>? trList = _memSurahTranslations['${surahNo}_$code'];
          if (trList == null) {
            final rawTr = box.get('cache_surah_tr_v3_${surahNo}_$code');
            if (rawTr is String && rawTr.isNotEmpty) {
              try {
                final decoded = jsonDecode(rawTr) as List<dynamic>;
                trList = decoded.map((e) => e.toString()).toList();
              } catch (_) {}
            }
          }
          if (trList == null) continue;
          for (int i = 0; i < trList.length; i++) {
            if (hits.length >= maxResults) break;
            final trText = trList[i];
            if (trText.toLowerCase().contains(lowerQuery)) {
              final ayahNo = i + 1;
              final dedupKey = '$surahNo:$ayahNo';
              if (seenKeys.add(dedupKey)) {
                hits.add(
                  QuranAyahSearchHit(
                    surahNumber: surahNo,
                    ayahNumber: ayahNo,
                    surahEnglishName:
                        summary?.englishName ?? 'Surah $surahNo',
                    surahArabicName: summary?.nameArabic ?? '',
                    snippet: trText,
                    editionCode: code,
                    isFromCache: true,
                  ),
                );
              }
            }
          }
        }
      }
    }

    return hits;
  }

  Future<({List<QuranAyahSearchHit> hits, bool offlineOrFailed})>
      searchAyahsOnline(
    String rawQuery, {
    String appLanguage = 'en',
    int maxResults = 16,
  }) async {
    final trimmed = rawQuery.trim();
    if (trimmed.length < 3) {
      return (hits: const <QuranAyahSearchHit>[], offlineOrFailed: false);
    }

    final bool isArabic = _arabicScriptRe.hasMatch(trimmed);
    final bool isMalayalam = _malayalamScriptRe.hasMatch(trimmed);

    final List<String> editionsToTry;
    final String queryParam;
    if (isArabic) {
      queryParam = normalizeArabicSearch(trimmed);
      editionsToTry = const ['quran-simple-clean', 'quran-uthmani'];
    } else if (isMalayalam) {
      queryParam = trimmed;
      editionsToTry = [ApiConfig.malayalamTranslationEdition];
    } else {
      queryParam = trimmed;
      editionsToTry = [ApiConfig.englishTranslationEdition];
    }

    if (queryParam.length < 2) {
      return (hits: const <QuranAyahSearchHit>[], offlineOrFailed: false);
    }

    bool hadNetworkFailure = false;

    for (final edition in editionsToTry) {
      try {
        final uri = Uri.parse(
          '${ApiConfig.quranBaseUrl}/search/${Uri.encodeComponent(queryParam)}/all/$edition',
        );
        final res = await http.get(uri).timeout(const Duration(seconds: 10));
        if (res.statusCode == 404) {
          return (hits: const <QuranAyahSearchHit>[], offlineOrFailed: false);
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          hadNetworkFailure = true;
          continue;
        }
        final decoded = jsonDecode(res.body);
        if (decoded is! Map) continue;
        final data = decoded['data'];
        if (data is! Map) {
          return (hits: const <QuranAyahSearchHit>[], offlineOrFailed: false);
        }
        final matches = (data['matches'] as List<dynamic>? ?? const []);
        final hits = <QuranAyahSearchHit>[];
        final seen = <String>{};
        for (final m in matches) {
          if (hits.length >= maxResults) break;
          if (m is! Map) continue;
          final surahMap = m['surah'] is Map
              ? Map<String, dynamic>.from(m['surah'] as Map)
              : const <String, dynamic>{};
          final surahNo = (surahMap['number'] as num?)?.toInt() ?? 0;
          final ayahNo = (m['numberInSurah'] as num?)?.toInt() ?? 0;
          final text = (m['text'] ?? '').toString().trim();
          if (surahNo <= 0 || ayahNo <= 0 || text.isEmpty) continue;
          final key = '$surahNo:$ayahNo';
          if (!seen.add(key)) continue;
          hits.add(
            QuranAyahSearchHit(
              surahNumber: surahNo,
              ayahNumber: ayahNo,
              surahEnglishName:
                  (surahMap['englishName'] ?? 'Surah $surahNo').toString(),
              surahArabicName: (surahMap['name'] ?? '').toString(),
              snippet: text,
              editionCode: isArabic ? 'ar' : (isMalayalam ? 'ml' : 'en'),
              isFromCache: false,
            ),
          );
        }
        if (hits.isNotEmpty || !isArabic) {
          return (hits: hits, offlineOrFailed: false);
        }
      } catch (_) {
        hadNetworkFailure = true;
      }
    }

    return (
      hits: const <QuranAyahSearchHit>[],
      offlineOrFailed: hadNetworkFailure,
    );
  }
}

class QuranAyahSearchHit {
  final int surahNumber;
  final int ayahNumber;
  final String surahEnglishName;
  final String surahArabicName;
  final String snippet;
  final String editionCode;
  final bool isFromCache;

  const QuranAyahSearchHit({
    required this.surahNumber,
    required this.ayahNumber,
    required this.surahEnglishName,
    required this.surahArabicName,
    required this.snippet,
    required this.editionCode,
    required this.isFromCache,
  });
}
