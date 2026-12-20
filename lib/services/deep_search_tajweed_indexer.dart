import 'package:flutter/material.dart';

import '../core/l10n/app_strings.dart';
import '../data/makharij_atlas_data.dart';
import '../data/tajweed_chart_data.dart';
import '../data/tajweed_primer_data.dart';
import '../data/ttq_curriculum_data.dart';
import '../models/deep_search_models.dart';
import 'quran_api_service.dart';
import 'tajweed_engine.dart';

class DeepSearchTajweedIndexer {
  const DeepSearchTajweedIndexer._();

  static List<DeepSearchResult> search({
    required String lowerQuery,
    required String normArQuery,
    required bool isArabicQuery,
    required AppStrings strings,
    required String expLang,
    required bool isDark,
  }) {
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

    int scoreFields(List<String?> primary, List<String?> secondary) {
      for (final f in primary) {
        if (matches(f)) {
          final norm = (f ?? '').trim().toLowerCase();
          if (norm == lowerQuery) return 96;
          if (norm.startsWith(lowerQuery)) return 88;
          return 80;
        }
      }
      for (final f in secondary) {
        if (matches(f)) return 64;
      }
      return 0;
    }

    String pickSnippet(List<String?> candidates) {
      for (final c in candidates) {
        if (c != null && matches(c)) {
          final clean = c.replaceAll(RegExp(r'\s+'), ' ').trim();
          return clean.length > 110 ? '${clean.substring(0, 108)}…' : clean;
        }
      }
      return '';
    }

    // 1. Tajweed Color Palette Rules
    for (final meta in TajweedEngine.legend) {
      final score = scoreFields(
        [meta.nameEn, meta.nameMl, meta.nameAr, meta.sampleAr],
        [meta.descEn, meta.descMl, meta.descAr],
      );
      if (score > 0) {
        final color = meta.colorFor(isDark);
        final desc = meta.descriptionFor(expLang);
        results.add(
          DeepSearchResult(
            id: 'tj_rule_${meta.rule.name}',
            category: DeepSearchCategory.tajweed,
            title: meta.titleFor(expLang),
            arabicPreview: meta.nameAr,
            breadcrumb: '${strings.tajweedGuideTitle} › ${strings.tajweedColorPaletteTab}',
            snippet: desc.length > 100 ? '${desc.substring(0, 98)}…' : desc,
            icon: Icons.palette_rounded,
            accent: color,
            score: score + 4,
            target: DeepTajweedRuleTarget(meta.rule),
          ),
        );
      }
    }

    // 2. Tajweed Brief Guide Chapters & Internal Blocks
    for (int ci = 0; ci < TajweedPrimerData.chapters.length; ci++) {
      final ch = TajweedPrimerData.chapters[ci];
      final accent = ch.accentFor(isDark);
      final chScore = scoreFields(
        [ch.title.en, ch.title.ml, ch.arabicTitle, ch.badge.en, ch.badge.ml],
        [ch.subtitle.en, ch.subtitle.ml],
      );
      if (chScore > 0) {
        results.add(
          DeepSearchResult(
            id: 'tj_primer_ch_${ch.id}',
            category: DeepSearchCategory.tajweed,
            title: ch.title.forLang(expLang),
            arabicPreview: ch.arabicTitle,
            breadcrumb: '${strings.tajweedGuideTitle} › ${strings.tajweedBriefGuideTab}',
            snippet: ch.subtitle.forLang(expLang),
            icon: Icons.menu_book_rounded,
            accent: accent,
            score: chScore,
            target: DeepTajweedPrimerTarget(chapterIndex: ci),
          ),
        );
      }

      for (int bi = 0; bi < ch.blocks.length; bi++) {
        final blk = ch.blocks[bi];
        String? blockTitle;
        String? blockArabic;
        final fields = <String?>[];
        if (blk is TajweedParagraphBlock) {
          blockTitle = blk.heading?.forLang(expLang);
          fields.addAll([blk.heading?.en, blk.heading?.ml, blk.body.en, blk.body.ml]);
        } else if (blk is TajweedCalloutBlock) {
          blockTitle = blk.title.forLang(expLang);
          fields.addAll([blk.title.en, blk.title.ml]);
          for (final pt in blk.points) {
            fields.addAll([pt.en, pt.ml]);
          }
        } else if (blk is TajweedRuleGroupBlock) {
          blockTitle = blk.title.forLang(expLang);
          fields.addAll([blk.title.en, blk.title.ml]);
          for (final item in blk.items) {
            fields.addAll([
              item.badgeAr,
              item.label?.en,
              item.label?.ml,
              item.description.en,
              item.description.ml,
              ...item.examplesAr,
            ]);
            if (blockArabic == null && item.badgeAr != null) {
              blockArabic = item.badgeAr;
            }
          }
        } else if (blk is TajweedMakharijTableBlock) {
          blockTitle = blk.caption?.forLang(expLang);
          fields.addAll([blk.caption?.en, blk.caption?.ml]);
          for (final r in blk.rows) {
            fields.addAll([r.letterAr, r.articulation.en, r.articulation.ml, r.exampleAr]);
          }
        } else if (blk is TajweedWaqfTableBlock) {
          blockTitle = blk.caption?.forLang(expLang);
          fields.addAll([blk.caption?.en, blk.caption?.ml]);
          for (final r in blk.rows) {
            fields.addAll([r.symbolAr, r.label.en, r.label.ml, r.meaning.en, r.meaning.ml]);
          }
        }

        final matchedText = pickSnippet(fields);
        if (matchedText.isNotEmpty) {
          final isTitleMatch = blockTitle != null && matches(blockTitle);
          results.add(
            DeepSearchResult(
              id: 'tj_primer_${ch.id}_b$bi',
              category: DeepSearchCategory.tajweed,
              title: blockTitle ?? ch.title.forLang(expLang),
              arabicPreview: blockArabic ?? ch.arabicTitle,
              breadcrumb:
                  '${strings.tajweedBriefGuideTab} › ${ch.title.forLang(expLang)}',
              snippet: matchedText,
              icon: Icons.article_outlined,
              accent: accent,
              score: isTitleMatch ? 82 : 66,
              target: DeepTajweedPrimerTarget(chapterIndex: ci, blockIndex: bi),
            ),
          );
        }
      }
    }

    // 3. TTQ Course Units, Lessons & Blocks
    for (final unit in TtqCurriculumData.allUnits) {
      for (final lesson in unit.lessons) {
        final accent = lesson.accentFor(isDark);
        final lessonScore = scoreFields(
          [lesson.title.en, lesson.title.ml, lesson.arabicTitle],
          [lesson.subtitle.en, lesson.subtitle.ml, unit.title.en, unit.title.ml],
        );
        if (lessonScore > 0) {
          results.add(
            DeepSearchResult(
              id: 'ttq_lesson_${lesson.id}',
              category: DeepSearchCategory.tajweed,
              title: lesson.title.forLang(expLang),
              arabicPreview: lesson.arabicTitle,
              breadcrumb:
                  '${strings.tajweedTtqTitle} › ${unit.title.forLang(expLang)}',
              snippet: lesson.subtitle.forLang(expLang),
              icon: Icons.school_rounded,
              accent: accent,
              score: lessonScore,
              target: DeepTtqLessonTarget(lessonId: lesson.id),
            ),
          );
        }

        for (int bi = 0; bi < lesson.blocks.length; bi++) {
          final blk = lesson.blocks[bi];
          String? blkTitle;
          final fields = <String?>[];
          if (blk is TtqIntroBlock) {
            blkTitle = blk.heading.forLang(expLang);
            fields.addAll([blk.heading.en, blk.heading.ml, blk.body.en, blk.body.ml, blk.highlightAr]);
          } else if (blk is TtqDiagramBlock) {
            blkTitle = blk.title.forLang(expLang);
            fields.addAll([blk.title.en, blk.title.ml, blk.caption.en, blk.caption.ml]);
          } else if (blk is TtqLetterGridBlock) {
            blkTitle = blk.title.forLang(expLang);
            fields.addAll([blk.title.en, blk.title.ml, blk.subtitle?.en, blk.subtitle?.ml]);
            for (final l in blk.letters) {
              fields.addAll([l.letterAr, l.nameAr, l.category.en, l.category.ml, l.note.en, l.note.ml, l.exampleAr]);
            }
          } else if (blk is TtqComparisonBlock) {
            blkTitle = blk.title.forLang(expLang);
            fields.addAll([blk.title.en, blk.title.ml, blk.leftTitle.en, blk.leftTitle.ml, blk.rightTitle.en, blk.rightTitle.ml]);
            for (final r in blk.rows) {
              fields.addAll([r.aspect.en, r.aspect.ml, r.leftValue.en, r.leftValue.ml, r.rightValue.en, r.rightValue.ml]);
            }
          } else if (blk is TtqRuleListBlock) {
            blkTitle = blk.title.forLang(expLang);
            fields.addAll([blk.title.en, blk.title.ml]);
            for (final item in blk.items) {
              fields.addAll([item.title.en, item.title.ml, item.badgeAr, item.detail.en, item.detail.ml, ...item.examplesAr]);
            }
          } else if (blk is TtqPoemBlock) {
            blkTitle = blk.title.forLang(expLang);
            fields.addAll([blk.title.en, blk.title.ml, ...blk.linesAr, blk.meaning.en, blk.meaning.ml]);
          } else if (blk is TtqAyahExamplesBlock) {
            blkTitle = blk.title.forLang(expLang);
            fields.addAll([blk.title.en, blk.title.ml]);
            for (final ex in blk.examples) {
              fields.addAll([ex.surahRef.en, ex.surahRef.ml, ex.arabicText, ex.ruleNote.en, ex.ruleNote.ml]);
            }
          }

          final snip = pickSnippet(fields);
          if (snip.isNotEmpty) {
            final isTitleMatch = blkTitle != null && matches(blkTitle);
            results.add(
              DeepSearchResult(
                id: 'ttq_${lesson.id}_b$bi',
                category: DeepSearchCategory.tajweed,
                title: blkTitle ?? lesson.title.forLang(expLang),
                arabicPreview: lesson.arabicTitle,
                breadcrumb:
                    '${strings.tajweedTtqTitle} › ${lesson.title.forLang(expLang)}',
                snippet: snip,
                icon: Icons.topic_outlined,
                accent: accent,
                score: isTitleMatch ? 81 : 65,
                target: DeepTtqLessonTarget(
                  lessonId: lesson.id,
                  blockIndex: bi,
                ),
              ),
            );
          }
        }
      }
    }

    // 4. Tajweed Chart Tables & Rows
    const chartAccent = Color(0xFFB45309);
    for (final table in TajweedChartData.ruleTables) {
      final tScore = scoreFields(
        [table.titleEn, table.titleMl, table.titleAr],
        const [],
      );
      if (tScore > 0) {
        results.add(
          DeepSearchResult(
            id: 'tj_chart_${table.id}',
            category: DeepSearchCategory.tajweed,
            title: expLang == 'ml' ? table.titleMl : table.titleEn,
            arabicPreview: table.titleAr,
            breadcrumb: '${strings.tajweedGuideTitle} › ${strings.tajweedChartTab}',
            snippet: '${table.rows.length} ${expLang == 'ml' ? 'നിയമങ്ങൾ' : 'rules'}',
            icon: Icons.table_chart_rounded,
            accent: chartAccent,
            score: tScore,
            target: DeepTajweedChartTarget(tableId: table.id),
          ),
        );
      }

      for (int ri = 0; ri < table.rows.length; ri++) {
        final r = table.rows[ri];
        final rScore = scoreFields(
          [r.ruleAr, r.ruleEn, r.ruleMl],
          [r.letters, r.lettersNoteEn, r.lettersNoteMl, ...r.examples],
        );
        if (rScore > 0) {
          results.add(
            DeepSearchResult(
              id: 'tj_chart_${table.id}_r$ri',
              category: DeepSearchCategory.tajweed,
              title: expLang == 'ml' ? '${r.ruleAr} — ${r.ruleMl}' : '${r.ruleAr} — ${r.ruleEn}',
              arabicPreview: r.letters,
              breadcrumb:
                  '${strings.tajweedChartTab} › ${expLang == 'ml' ? table.titleMl : table.titleEn}',
              snippet: r.examples.isNotEmpty ? r.examples.join(' · ') : r.letters,
              icon: Icons.table_rows_rounded,
              accent: chartAccent,
              score: rScore,
              target: DeepTajweedChartTarget(tableId: table.id, rowIndex: ri),
            ),
          );
        }
      }
    }

    for (int wi = 0; wi < TajweedChartData.waqfRows.length; wi++) {
      final w = TajweedChartData.waqfRows[wi];
      final wScore = scoreFields(
        [w.sign, w.nameAr, w.meaningEn, w.meaningMl],
        [TajweedChartData.waqfTitleEn, TajweedChartData.waqfTitleMl],
      );
      if (wScore > 0) {
        results.add(
          DeepSearchResult(
            id: 'tj_chart_waqf_$wi',
            category: DeepSearchCategory.tajweed,
            title: '${w.sign} · ${w.nameAr}',
            arabicPreview: w.sign,
            breadcrumb:
                '${strings.tajweedChartTab} › ${expLang == 'ml' ? TajweedChartData.waqfTitleMl : TajweedChartData.waqfTitleEn}',
            snippet: expLang == 'ml' ? w.meaningMl : w.meaningEn,
            icon: Icons.pause_circle_outline_rounded,
            accent: chartAccent,
            score: wScore,
            target: DeepTajweedChartTarget(tableId: 'waqf_signs', rowIndex: wi),
          ),
        );
      }
    }

    // 5. Makharij Photo Atlas Letters & Comparison Pairs
    const atlasAccent = Color(0xFF0F766E);
    for (final entry in MakharijAtlasData.entries) {
      final score = scoreFields(
        [entry.letterAr, entry.nameEn, entry.nameMl, entry.nameAr],
        [
          entry.subZone.en,
          entry.subZone.ml,
          entry.articulation.en,
          entry.articulation.ml,
          entry.mistakeToAvoid.en,
          entry.mistakeToAvoid.ml,
          ...entry.examplesAr,
        ],
      );
      if (score > 0) {
        results.add(
          DeepSearchResult(
            id: 'mk_letter_${entry.id}',
            category: DeepSearchCategory.tajweed,
            title: '${entry.letterAr} — ${expLang == 'ml' ? entry.nameMl : entry.nameEn}',
            arabicPreview: entry.nameAr,
            breadcrumb:
                '${strings.tajweedMakharijAtlasTab} › ${entry.subZone.forLang(expLang)}',
            snippet: entry.articulation.forLang(expLang),
            icon: Icons.record_voice_over_rounded,
            accent: atlasAccent,
            score: score + 2,
            target: DeepMakharijTarget(letterId: entry.id),
          ),
        );
      }
    }

    for (final group in MakharijAtlasData.comparisonGroups) {
      final fields = <String?>[
        group.titleAr,
        group.title.en,
        group.title.ml,
        group.subtitle.en,
        group.subtitle.ml,
        group.tip.en,
        group.tip.ml,
        for (final it in group.items) ...[
          it.lettersAr,
          it.nameAr,
          it.posture.en,
          it.posture.ml,
          it.keyCue.en,
          it.keyCue.ml,
          it.exampleAr,
        ],
      ];
      if (fields.any(matches)) {
        // Pick first two distinct atlas entries belonging to this compareGroupId
        final pairEntries = MakharijAtlasData.entries
            .where((e) => e.compareGroupId == group.id)
            .toList();
        final idA = pairEntries.isNotEmpty ? pairEntries.first.id : null;
        final idB = pairEntries.length > 1 ? pairEntries[1].id : null;
        results.add(
          DeepSearchResult(
            id: 'mk_cmp_${group.id}',
            category: DeepSearchCategory.tajweed,
            title: group.title.forLang(expLang),
            arabicPreview: group.titleAr,
            breadcrumb:
                '${strings.tajweedMakharijAtlasTab} › ${expLang == 'ml' ? 'താരതമ്യം' : 'Compare'}',
            snippet: group.subtitle.forLang(expLang),
            icon: Icons.compare_arrows_rounded,
            accent: atlasAccent,
            score: 74,
            target: DeepMakharijTarget(compareIdA: idA, compareIdB: idB),
          ),
        );
      }
    }

    return results;
  }
}
