'use client';

import React, { useEffect, useMemo, useState } from 'react';
import {
  BookOpen,
  CheckCircle2,
  Copy,
  HandHeart,
  Hourglass,
  RotateCcw,
  Search,
  Star,
  X,
} from 'lucide-react';
import { useIbadia } from '@/context/IbadiaProvider';
import {
  ADHKAR_ENTRIES,
  COMING_SOON_DUA_CATEGORIES,
  DHIKR_CATEGORY_KEYS,
  DUA_CATEGORY_KEYS,
} from '@/data/adhkar';
import { formatDateKey } from '@/lib/islamicFeaturesApi';
import {
  loadAdhkarCounts,
  loadAdhkarFavorites,
  saveAdhkarCountsNow,
  saveAdhkarFavoritesNow,
} from '@/lib/storage';
import type { AdhkarCategory, AdhkarKind } from '@/types';

type AdhkarFilter = 'all' | AdhkarCategory | 'favorites';

export function AdhkarView() {
  const { settings, t, showToast } = useIbadia();
  const todayKey = formatDateKey(new Date());

  const [kind, setKind] = useState<AdhkarKind>('dhikr');
  const [filter, setFilter] = useState<AdhkarFilter>('all');
  const [query, setQuery] = useState('');
  const [counts, setCounts] = useState<Record<string, number>>({});
  const [favorites, setFavorites] = useState<string[]>([]);

  useEffect(() => {
    let active = true;
    void Promise.resolve().then(() => {
      if (!active) return;
      setCounts(loadAdhkarCounts(todayKey));
      setFavorites(loadAdhkarFavorites());
    });
    return () => {
      active = false;
    };
  }, [todayKey]);

  const categoryLabel = (cat: AdhkarCategory): string => {
    switch (cat) {
      case 'morning':
        return t.morningAdhkar;
      case 'evening':
        return t.eveningAdhkar;
      case 'after_salah':
        return t.afterSalahAdhkar;
      case 'inside_salah':
        return t.insideSalahCategory;
      case 'adhan_iqamah':
        return t.adhanIqamahCategory;
      case 'general_daily':
        return t.generalDailyDuasCategory;
      case 'after_five_prayers':
        return t.afterFivePrayersDuaCategory;
      case 'after_adhan':
        return t.afterAdhanDuaCategory;
      case 'after_wudu':
        return t.afterWuduDuaCategory;
      case 'tarawih':
        return t.tarawihDuasCategory;
      case 'sunnah_prayers':
        return t.sunnahPrayerDuasCategory;
      default:
        return t.dailyDuasCategory;
    }
  };

  const isComingSoon =
    kind === 'dua' &&
    COMING_SOON_DUA_CATEGORIES.includes(filter as AdhkarCategory);

  const kindEntries = useMemo(
    () => ADHKAR_ENTRIES.filter((e) => e.kind === kind),
    [kind]
  );

  const filtered = useMemo(() => {
    if (isComingSoon) return [];
    const q = query.trim().toLowerCase();
    return kindEntries.filter((e) => {
      const catMatch =
        filter === 'all'
          ? true
          : filter === 'favorites'
          ? favorites.includes(e.id)
          : e.category === filter;
      if (!catMatch) return false;
      if (!q) return true;
      return (
        e.titleEn.toLowerCase().includes(q) ||
        e.titleMl.toLowerCase().includes(q) ||
        e.reference.toLowerCase().includes(q) ||
        categoryLabel(e.category).toLowerCase().includes(q) ||
        e.arabic.includes(query.trim())
      );
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [kindEntries, filter, favorites, query, isComingSoon, settings.appLanguage]);

  const completedCount = useMemo(
    () =>
      filtered.filter((e) => (counts[e.id] ?? 0) >= e.targetCount).length,
    [filtered, counts]
  );

  const incrementEntry = (id: string, target: number) => {
    setCounts((prev) => {
      const cur = prev[id] ?? 0;
      if (cur >= target) return prev;
      const next = { ...prev, [id]: cur + 1 };
      saveAdhkarCountsNow(todayKey, next);
      if (typeof navigator !== 'undefined' && navigator.vibrate) {
        navigator.vibrate(cur + 1 >= target ? 35 : 15);
      }
      return next;
    });
  };

  const toggleFavorite = (id: string) => {
    setFavorites((prev) => {
      const next = prev.includes(id)
        ? prev.filter((x) => x !== id)
        : [...prev, id];
      saveAdhkarFavoritesNow(next);
      return next;
    });
  };

  const resetProgress = () => {
    setCounts({});
    saveAdhkarCountsNow(todayKey, {});
    showToast(t.resetTodayProgress);
  };

  const categoryKeys =
    kind === 'dhikr' ? DHIKR_CATEGORY_KEYS : DUA_CATEGORY_KEYS;

  const tabs: Array<{ id: AdhkarFilter; label: string }> = [
    { id: 'all', label: t.allAdhkarLabel },
    ...categoryKeys.map((key) => ({ id: key, label: categoryLabel(key) })),
    { id: 'favorites', label: t.favoritesOnlyLabel },
  ];

  const pct =
    filtered.length > 0
      ? Math.round((completedCount / filtered.length) * 100)
      : 0;

  return (
    <div className="mx-auto max-w-4xl px-4 pb-28 space-y-4">
      {/* Top Controls Card */}
      <div className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-4 shadow-sm space-y-3">
        {/* 2-Tab Kind Switcher: Dhikrs | Duas */}
        <div className="grid grid-cols-2 gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)]/70 p-1">
          <button
            type="button"
            onClick={() => {
              setKind('dhikr');
              setFilter('all');
            }}
            className={`min-h-[44px] inline-flex items-center justify-center gap-2 rounded-lg px-3 py-2 text-xs sm:text-sm font-extrabold transition ${
              kind === 'dhikr'
                ? 'bg-emerald-700 text-white shadow-sm'
                : 'text-[var(--text-secondary)] hover:text-[var(--text-primary)]'
            }`}
          >
            <BookOpen className="w-4 h-4 shrink-0" />
            <span>{t.dhikrTabLabel}</span>
          </button>
          <button
            type="button"
            onClick={() => {
              setKind('dua');
              setFilter('all');
            }}
            className={`min-h-[44px] inline-flex items-center justify-center gap-2 rounded-lg px-3 py-2 text-xs sm:text-sm font-extrabold transition ${
              kind === 'dua'
                ? 'bg-emerald-700 text-white shadow-sm'
                : 'text-[var(--text-secondary)] hover:text-[var(--text-primary)]'
            }`}
          >
            <HandHeart className="w-4 h-4 shrink-0" />
            <span>{t.duaTabLabel}</span>
          </button>
        </div>

        <div className="flex items-center justify-between gap-2">
          <p className="text-xs text-[var(--text-secondary)]">
            {t.hisnulMuslimNote}
          </p>
          <button
            type="button"
            onClick={resetProgress}
            className="inline-flex items-center gap-1 rounded-xl border border-[var(--border-color)] px-2.5 py-1.5 text-xs font-bold text-[var(--text-secondary)] hover:bg-[var(--bg-elevated)] shrink-0"
          >
            <RotateCcw className="w-3.5 h-3.5" />
            <span>{t.resetTodayProgress}</span>
          </button>
        </div>

        {/* Search Bar */}
        <div className="relative">
          <Search className="w-4 h-4 text-[var(--text-muted)] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
          <input
            type="text"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder={t.dashboardSearchHint}
            className="w-full rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)]/40 pl-9 pr-9 py-2 text-xs sm:text-sm text-[var(--text-primary)] placeholder:text-[var(--text-muted)] focus:outline-none focus:ring-2 focus:ring-emerald-600/30"
          />
          {query && (
            <button
              type="button"
              onClick={() => setQuery('')}
              className="absolute right-2.5 top-1/2 -translate-y-1/2 p-1 rounded-lg text-[var(--text-muted)] hover:bg-[var(--bg-elevated)]"
              aria-label="Clear"
            >
              <X className="w-3.5 h-3.5" />
            </button>
          )}
        </div>

        {/* Progress Bar */}
        {!isComingSoon && filtered.length > 0 && (
          <div className="space-y-1">
            <div className="flex justify-between text-xs font-bold tabular-nums">
              <span className="text-[var(--emerald-primary)]">
                {completedCount} / {filtered.length} {t.completedLabel}
              </span>
              <span>{pct}%</span>
            </div>
            <div className="h-2 rounded-lg bg-[var(--bg-elevated)] overflow-hidden">
              <div
                className="h-full bg-emerald-700 transition-all duration-300"
                style={{ width: `${pct}%` }}
              />
            </div>
          </div>
        )}

        {/* Category Tabs */}
        <div className="flex gap-1.5 overflow-x-auto pb-1">
          {tabs.map((tab) => (
            <button
              key={tab.id}
              type="button"
              onClick={() => setFilter(tab.id)}
              className={`shrink-0 rounded-xl px-3 py-1.5 text-xs font-bold border transition ${
                filter === tab.id
                  ? 'bg-emerald-700 text-white border-emerald-700'
                  : 'border-[var(--border-color)] bg-[var(--bg-elevated)]/50 text-[var(--text-secondary)] hover:border-emerald-600/40'
              }`}
            >
              {tab.label}
            </button>
          ))}
        </div>
      </div>

      {/* Coming Soon Panel for Tarawih & Sunnah Prayer Duas */}
      {isComingSoon ? (
        <div className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] px-6 py-10 text-center space-y-3 shadow-sm">
          <div className="mx-auto w-14 h-14 rounded-2xl bg-[var(--emerald-soft)] text-[var(--emerald-primary)] flex items-center justify-center">
            <Hourglass className="w-7 h-7" />
          </div>
          <h3 className="text-base sm:text-lg font-extrabold text-[var(--text-primary)]">
            {categoryLabel(filter as AdhkarCategory)}
          </h3>
          <span className="inline-block rounded-lg bg-[var(--emerald-soft)] px-3 py-1 text-xs font-extrabold text-[var(--emerald-primary)]">
            {t.comingSoonLabel}
          </span>
          <p className="mx-auto max-w-md text-xs sm:text-sm leading-relaxed text-[var(--text-secondary)]">
            {t.comingSoonUpdatingDesc}
          </p>
        </div>
      ) : filtered.length === 0 ? (
        <div className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-8 text-center text-sm text-[var(--text-muted)]">
          {t.noSearchResults}
        </div>
      ) : (
        /* Adhkar / Dua Cards */
        <div className="space-y-3">
          {filtered.map((entry) => {
            const cur = counts[entry.id] ?? 0;
            const done = cur >= entry.targetCount;
            const isFav = favorites.includes(entry.id);
            const titleText =
              settings.appLanguage === 'ml' ? entry.titleMl : entry.titleEn;
            const translationText =
              settings.appLanguage === 'ml'
                ? entry.translationMl
                : entry.translationEn;

            return (
              <div
                key={entry.id}
                onClick={() => incrementEntry(entry.id, entry.targetCount)}
                className={`cursor-pointer rounded-2xl border p-4 sm:p-5 transition select-none ${
                  done
                    ? 'border-emerald-600/50 bg-[var(--emerald-soft)]/50'
                    : 'border-[var(--border-color)] bg-[var(--bg-card)] hover:border-emerald-600/40'
                }`}
              >
                <div className="flex items-start justify-between gap-3">
                  <div>
                    <span className="inline-block rounded-md bg-[var(--bg-elevated)] px-2 py-0.5 text-[10px] font-bold text-[var(--text-secondary)] mb-1">
                      {categoryLabel(entry.category)}
                    </span>
                    <h3 className="text-sm font-extrabold text-[var(--text-primary)]">
                      {titleText}
                    </h3>
                    <p className="text-[11px] text-[var(--text-muted)] mt-0.5">
                      {entry.reference}
                    </p>
                  </div>

                  <div
                    className="flex items-center gap-1 shrink-0"
                    onClick={(e) => e.stopPropagation()}
                  >
                    <button
                      type="button"
                      onClick={() => toggleFavorite(entry.id)}
                      className={`p-2 rounded-xl hover:bg-[var(--bg-elevated)] ${
                        isFav
                          ? 'text-[var(--gold-accent)]'
                          : 'text-[var(--text-muted)]'
                      }`}
                    >
                      <Star
                        className="w-4 h-4"
                        fill={isFav ? 'currentColor' : 'none'}
                      />
                    </button>
                    <button
                      type="button"
                      onClick={async () => {
                        await navigator.clipboard
                          .writeText(
                            `${entry.arabic}\n\n${translationText}\n— ${entry.reference}`
                          )
                          .catch(() => {});
                        showToast(t.copiedNameNotice);
                      }}
                      className="p-2 rounded-xl hover:bg-[var(--bg-elevated)] text-[var(--text-muted)]"
                    >
                      <Copy className="w-4 h-4" />
                    </button>
                  </div>
                </div>

                <p
                  dir="rtl"
                  className="mt-3 font-arabic text-2xl leading-[2.1] text-right text-[var(--text-primary)]"
                >
                  {entry.arabic}
                </p>

                <p
                  className={`mt-3 text-sm leading-relaxed text-[var(--text-secondary)] ${
                    settings.appLanguage === 'ml' ? 'font-malayalam' : ''
                  }`}
                >
                  {translationText}
                </p>

                <div className="mt-4 pt-3 border-t border-[var(--border-color)]/70 flex items-center justify-between">
                  <span className="text-xs font-bold tabular-nums text-[var(--emerald-primary)]">
                    {cur} / {entry.targetCount}
                  </span>
                  {done ? (
                    <span className="inline-flex items-center gap-1 text-xs font-bold text-[var(--emerald-primary)]">
                      <CheckCircle2 className="w-4 h-4" />
                      {t.completedLabel}
                    </span>
                  ) : (
                    <span className="text-xs font-semibold text-[var(--text-muted)]">
                      {t.tapToCount} (+1)
                    </span>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}

