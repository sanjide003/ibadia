import 'package:flutter/material.dart';

import '../screens/ibadah_guide_screen.dart';
import '../services/tajweed_engine.dart';

enum DeepSearchCategory {
  all,
  quran,
  ibadah,
  adhkar,
  tajweed,
  namesAndTools,
}

sealed class DeepSearchTarget {
  const DeepSearchTarget();
}

class DeepSurahTarget extends DeepSearchTarget {
  final int surahNumber;
  const DeepSurahTarget(this.surahNumber);
}

class DeepAyahTarget extends DeepSearchTarget {
  final int surahNumber;
  final int ayahNumber;
  const DeepAyahTarget(this.surahNumber, this.ayahNumber);
}

class DeepIbadahTarget extends DeepSearchTarget {
  final IbadahSection section;
  final int itemIndex;
  final String? anchorId;

  const DeepIbadahTarget({
    required this.section,
    required this.itemIndex,
    this.anchorId,
  });
}

class DeepAdhkarTarget extends DeepSearchTarget {
  final String kind; // 'dhikr' | 'dua'
  final String categoryKey;
  final String entryId;

  const DeepAdhkarTarget({
    required this.kind,
    required this.categoryKey,
    required this.entryId,
  });
}

class DeepTasbihTarget extends DeepSearchTarget {
  final String presetId;
  const DeepTasbihTarget(this.presetId);
}

class DeepAsmaulHusnaTarget extends DeepSearchTarget {
  final int nameNumber;
  const DeepAsmaulHusnaTarget(this.nameNumber);
}

class DeepTajweedRuleTarget extends DeepSearchTarget {
  final TajweedRule rule;
  const DeepTajweedRuleTarget(this.rule);
}

class DeepTajweedPrimerTarget extends DeepSearchTarget {
  final int chapterIndex;
  final int? blockIndex;

  const DeepTajweedPrimerTarget({
    required this.chapterIndex,
    this.blockIndex,
  });
}

class DeepTtqLessonTarget extends DeepSearchTarget {
  final String lessonId;
  final int? blockIndex;

  const DeepTtqLessonTarget({
    required this.lessonId,
    this.blockIndex,
  });
}

class DeepTajweedChartTarget extends DeepSearchTarget {
  final String tableId; // 'noon_sakinah' | 'meem_sakinah' | 'waqf_signs'
  final int? rowIndex;

  const DeepTajweedChartTarget({
    required this.tableId,
    this.rowIndex,
  });
}

class DeepMakharijTarget extends DeepSearchTarget {
  final String? letterId;
  final String? compareIdA;
  final String? compareIdB;

  const DeepMakharijTarget({
    this.letterId,
    this.compareIdA,
    this.compareIdB,
  });
}

class DeepFeatureActionTarget extends DeepSearchTarget {
  final String featureId;
  const DeepFeatureActionTarget(this.featureId);
}

class DeepMajlisunnoorTarget extends DeepSearchTarget {
  final String? anchorId;
  const DeepMajlisunnoorTarget({this.anchorId});
}

class DeepHaddadTarget extends DeepSearchTarget {
  final String? anchorId;
  const DeepHaddadTarget({this.anchorId});
}

class DeepSearchResult {
  final String id;
  final DeepSearchCategory category;
  final String title;
  final String? arabicPreview;
  final String breadcrumb;
  final String? snippet;
  final IconData icon;
  final Color accent;
  final int score;
  final bool isDirectJump;
  final DeepSearchTarget target;

  const DeepSearchResult({
    required this.id,
    required this.category,
    required this.title,
    this.arabicPreview,
    required this.breadcrumb,
    this.snippet,
    required this.icon,
    required this.accent,
    required this.score,
    this.isDirectJump = true,
    required this.target,
  });
}
