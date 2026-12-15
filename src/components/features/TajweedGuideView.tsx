'use client';

import React, { useState } from 'react';
import { BookOpenCheck, Table2 } from 'lucide-react';
import { useIbadia } from '@/context/IbadiaProvider';
import { TajweedText } from '@/components/TajweedText';
import { TAJWEED_LEGEND } from '@/lib/tajweedEngine';
import {
  TAJWEED_CHART_COLUMNS,
  TAJWEED_RULE_CHART_TABLES,
  WAQF_CHART_ROWS,
} from '@/data/tajweedChart';

export function TajweedGuideView() {
  const { settings, updateSettings, t } = useIbadia();
  const [activeTab, setActiveTab] = useState<'lessons' | 'chart'>('lessons');
  const isDark = settings.themeMode === 'dark';

  return (
    <div className="mx-auto max-w-4xl px-4 pb-28 space-y-4">
      {/* Top Bar + 2-Tab Switcher */}
      <div className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-4 shadow-sm space-y-3">
        <div className="flex items-center justify-between gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <div className="w-10 h-10 rounded-xl bg-[var(--emerald-soft)] text-[var(--emerald-primary)] flex items-center justify-center shrink-0">
              <BookOpenCheck className="w-5 h-5" />
            </div>
            <div className="min-w-0">
              <h2 className="text-sm sm:text-base font-bold text-[var(--text-primary)] truncate">
                {t.tajweedGuideTitle}
              </h2>
              <p className="text-xs text-[var(--text-muted)] truncate">
                {activeTab === 'lessons'
                  ? t.tajweedColorCoding
                  : t.tajweedChartSubtitle}
              </p>
            </div>
          </div>

          {activeTab === 'lessons' && (
            <label className="inline-flex items-center gap-2 cursor-pointer shrink-0">
              <span className="text-xs font-bold text-[var(--text-secondary)]">
                {settings.tajweedEnabled ? 'ON' : 'OFF'}
              </span>
              <input
                type="checkbox"
                checked={settings.tajweedEnabled}
                onChange={(e) =>
                  updateSettings({ tajweedEnabled: e.target.checked })
                }
                className="w-4 h-4 accent-emerald-700"
              />
            </label>
          )}
        </div>

        {/* 2 Tabs: Color Guide & Lessons | Tajweed Chart */}
        <div className="grid grid-cols-2 gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)]/70 p-1">
          <button
            type="button"
            onClick={() => setActiveTab('lessons')}
            className={`min-h-[44px] inline-flex items-center justify-center gap-2 rounded-lg px-3 py-2 text-xs sm:text-sm font-extrabold transition ${
              activeTab === 'lessons'
                ? 'bg-emerald-700 text-white shadow-sm'
                : 'text-[var(--text-secondary)] hover:text-[var(--text-primary)]'
            }`}
          >
            <BookOpenCheck className="w-4 h-4 shrink-0" />
            <span className="truncate">{t.tajweedGuideLessonsTab}</span>
          </button>
          <button
            type="button"
            onClick={() => setActiveTab('chart')}
            className={`min-h-[44px] inline-flex items-center justify-center gap-2 rounded-lg px-3 py-2 text-xs sm:text-sm font-extrabold transition ${
              activeTab === 'chart'
                ? 'bg-emerald-700 text-white shadow-sm'
                : 'text-[var(--text-secondary)] hover:text-[var(--text-primary)]'
            }`}
          >
            <Table2 className="w-4 h-4 shrink-0" />
            <span className="truncate">{t.tajweedChartTab}</span>
          </button>
        </div>
      </div>

      {activeTab === 'lessons' ? (
        <>
          {/* Interactive Live Preview Sample */}
          <div className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-4 text-center space-y-2">
            <p className="text-[11px] font-bold uppercase tracking-wider text-[var(--text-muted)]">
              Tap any colored letter to inspect rule
            </p>
            <div
              dir="rtl"
              className="font-arabic text-3xl leading-[2.1] text-[var(--text-primary)]"
            >
              <TajweedText
                text="بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ ۝ إِنَّا أَعْطَيْنَاكَ ٱلْكَوْثَرَ ۝ قُلْ هُوَ ٱللَّهُ أَحَدٌ"
                enabled={true}
              />
            </div>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            {TAJWEED_LEGEND.map((item) => {
              const color = isDark ? item.darkColor : item.lightColor;
              const title =
                settings.appLanguage === 'ml'
                  ? item.nameMl
                  : settings.appLanguage === 'ar'
                  ? item.nameAr
                  : item.nameEn;
              const desc =
                settings.appLanguage === 'ml'
                  ? item.descMl
                  : settings.appLanguage === 'ar'
                  ? item.descAr
                  : item.descEn;

              return (
                <div
                  key={item.rule}
                  className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-4 space-y-2"
                >
                  <div className="flex items-center justify-between gap-2">
                    <div className="flex items-center gap-2.5 min-w-0">
                      <span
                        className="w-3.5 h-3.5 rounded-full shrink-0"
                        style={{ backgroundColor: color }}
                      />
                      <h3 className="text-sm font-bold text-[var(--text-primary)] truncate">
                        {title}
                      </h3>
                    </div>
                    <span
                      dir="rtl"
                      className="font-arabic text-lg font-bold shrink-0"
                      style={{ color }}
                    >
                      {item.sampleAr}
                    </span>
                  </div>
                  <p className="text-xs leading-relaxed text-[var(--text-secondary)]">
                    {desc}
                  </p>
                </div>
              );
            })}
          </div>
        </>
      ) : (
        <div className="space-y-5">
          {/* Tables 1 & 2: Noon Sakinah & Meem Sakinah */}
          {TAJWEED_RULE_CHART_TABLES.map((table) => (
            <div
              key={table.id}
              className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] overflow-hidden shadow-sm"
            >
              <div className="bg-emerald-800 text-white px-4 py-3.5 text-center space-y-1">
                <p dir="rtl" className="font-arabic text-2xl font-bold leading-snug">
                  {table.titleAr}
                </p>
                <p
                  dir="rtl"
                  className="font-arabi-malayalam text-xl text-emerald-100 leading-relaxed"
                >
                  {table.titleArabiMl}
                </p>
                <p className="text-xs font-semibold text-emerald-50/90 font-malayalam">
                  {settings.appLanguage === 'en' ? table.titleEn : table.titleMl}
                </p>
              </div>

              {/* Column Captions */}
              <div
                dir="rtl"
                className="grid grid-cols-3 bg-[var(--bg-elevated)] border-b border-[var(--border-color)] px-3 py-2 text-center font-arabi-malayalam text-sm sm:text-base font-bold text-[var(--emerald-primary)]"
              >
                <span>{TAJWEED_CHART_COLUMNS.ruleArabiMl}</span>
                <span>{TAJWEED_CHART_COLUMNS.lettersArabiMl}</span>
                <span>{TAJWEED_CHART_COLUMNS.examplesArabiMl}</span>
              </div>

              <div className="divide-y divide-[var(--border-color)]">
                {table.rows.map((row) => (
                  <div
                    key={`${table.id}-${row.index}`}
                    className="p-4 space-y-3"
                  >
                    <div className="flex items-start justify-between gap-3">
                      <div className="flex items-center gap-2.5">
                        <span className="w-7 h-7 rounded-lg bg-[var(--emerald-soft)] text-[var(--emerald-primary)] text-xs font-extrabold flex items-center justify-center shrink-0">
                          {row.index}
                        </span>
                        <div>
                          <p className="text-xs sm:text-sm font-bold text-[var(--text-primary)] font-malayalam">
                            {settings.appLanguage === 'en'
                              ? row.ruleEn
                              : row.ruleMl}
                          </p>
                        </div>
                      </div>
                      <div dir="rtl" className="text-right shrink-0">
                        <p className="font-arabic text-xl font-bold text-[var(--emerald-primary)]">
                          {row.ruleAr}
                        </p>
                      </div>
                    </div>

                    <p
                      dir="rtl"
                      className="font-arabi-malayalam text-xl leading-[1.85] text-right text-[var(--text-primary)]"
                    >
                      {row.ruleArabiMl}
                    </p>

                    <div className="rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)]/60 p-3 space-y-2 text-center">
                      <p
                        dir="rtl"
                        className="font-arabic text-xl font-bold text-[var(--text-primary)] leading-relaxed"
                      >
                        {row.letters}
                      </p>
                      {row.lettersNoteArabiMl && (
                        <p
                          dir="rtl"
                          className="font-arabi-malayalam text-base text-[var(--text-secondary)]"
                        >
                          {row.lettersNoteArabiMl}
                        </p>
                      )}
                      {row.lettersNoteMl && (
                        <p className="text-[11px] text-[var(--text-muted)] font-malayalam">
                          {row.lettersNoteMl}
                        </p>
                      )}
                      <div className="border-t border-[var(--border-color)] pt-2">
                        <p
                          dir="rtl"
                          className="font-arabic text-xl font-bold text-[var(--emerald-primary)] leading-relaxed"
                        >
                          {row.examples.join('   ·   ')}
                        </p>
                      </div>
                    </div>
                  </div>
                ))}
              </div>
            </div>
          ))}

          {/* Table 3: Waqf Signs */}
          <div className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] overflow-hidden shadow-sm">
            <div className="bg-emerald-800 text-white px-4 py-3.5 text-center space-y-1">
              <p dir="rtl" className="font-arabic text-2xl font-bold leading-snug">
                {TAJWEED_CHART_COLUMNS.waqfTitleAr}
              </p>
              <p
                dir="rtl"
                className="font-arabi-malayalam text-xl text-emerald-100 leading-relaxed"
              >
                {TAJWEED_CHART_COLUMNS.waqfTitleArabiMl}
              </p>
              <p className="text-xs font-semibold text-emerald-50/90 font-malayalam">
                {settings.appLanguage === 'en'
                  ? TAJWEED_CHART_COLUMNS.waqfTitleEn
                  : TAJWEED_CHART_COLUMNS.waqfTitleMl}
              </p>
            </div>

            <div
              dir="rtl"
              className="grid grid-cols-5 bg-[var(--bg-elevated)] border-b border-[var(--border-color)] px-3 py-2 text-center font-arabi-malayalam text-sm sm:text-base font-bold text-[var(--emerald-primary)]"
            >
              <span className="col-span-2">
                {TAJWEED_CHART_COLUMNS.waqfSignArabiMl}
              </span>
              <span className="col-span-3">
                {TAJWEED_CHART_COLUMNS.waqfMeaningArabiMl}
              </span>
            </div>

            <div className="divide-y divide-[var(--border-color)]">
              {WAQF_CHART_ROWS.map((row) => (
                <div
                  key={row.sign}
                  className="p-3.5 sm:p-4 flex items-center gap-3.5"
                >
                  <div
                    dir="rtl"
                    className="w-16 min-h-[48px] rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)]/70 flex items-center justify-center px-2 py-1.5 font-arabic text-2xl font-bold text-[var(--emerald-primary)] shrink-0"
                  >
                    {row.sign}
                  </div>
                  <div className="flex-1 min-w-0 space-y-0.5">
                    <p
                      dir="rtl"
                      className="font-arabic text-lg font-bold text-[var(--emerald-primary)] text-right"
                    >
                      {row.nameAr}
                    </p>
                    <p
                      dir="rtl"
                      className="font-arabi-malayalam text-lg sm:text-xl leading-[1.8] text-right text-[var(--text-primary)]"
                    >
                      {row.meaningArabiMl}
                    </p>
                    <p className="text-xs text-[var(--text-secondary)] font-malayalam">
                      {settings.appLanguage === 'en'
                        ? row.meaningEn
                        : row.meaningMl}
                    </p>
                  </div>
                </div>
              ))}
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

