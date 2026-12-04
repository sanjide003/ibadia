'use client';

import React, { useState } from 'react';
import { CornerDownLeft, Delete, Globe2, Space } from 'lucide-react';
import {
  LAYER1_CONSONANT_ROWS,
  LAYER1_DIACRITIC_BAR,
  LAYER2_ARABIC_LETTERS,
  LAYER2_NUMERALS,
  LAYER2_TANWEEN_AND_MARKS,
} from '@/lib/arabiMalayalamEngine';

interface ArabiMalayalamKeyboardProps {
  onTapDiacritic: (mark: string) => void;
  onTapText: (text: string) => void;
  onBackspace: () => void;
  onSpace: () => void;
  onEnter: () => void;
}

export function ArabiMalayalamKeyboard({
  onTapDiacritic,
  onTapText,
  onBackspace,
  onSpace,
  onEnter,
}: ArabiMalayalamKeyboardProps) {
  const [layer2, setLayer2] = useState(false);

  const keyBaseClass =
    'min-h-[44px] rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] hover:bg-[var(--bg-elevated)] active:scale-[0.97] transition flex items-center justify-center shadow-xs select-none cursor-pointer';

  const diacriticClass =
    'min-h-[44px] rounded-xl border border-emerald-600/35 bg-emerald-500/10 hover:bg-emerald-500/20 active:scale-[0.97] transition flex items-center justify-center shadow-xs select-none cursor-pointer text-emerald-700 dark:text-emerald-300';

  return (
    <div
      dir="rtl"
      className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-elevated)] p-2.5 sm:p-3 space-y-2 shadow-sm"
    >
      {/* Top Diacritic & Long-Vowel Bar */}
      <div className="grid grid-cols-6 sm:grid-cols-12 gap-1.5">
        {LAYER1_DIACRITIC_BAR.map((item) => (
          <button
            key={item.label + item.value}
            type="button"
            onClick={() =>
              item.isDiacritic ? onTapDiacritic(item.value) : onTapText(item.value)
            }
            className={`${item.isDiacritic ? diacriticClass : keyBaseClass} font-arabi-malayalam text-xl sm:text-2xl font-bold px-1`}
          >
            {item.label}
          </button>
        ))}
      </div>

      {/* Main Key Grid: Layer 1 (Aksharamala) OR Layer 2 (Arabic + Tanween + Numerals) */}
      {!layer2 ? (
        <div className="space-y-1.5">
          {LAYER1_CONSONANT_ROWS.map((row, rIdx) => (
            <div
              key={rIdx}
              className="grid gap-1.5"
              style={{
                gridTemplateColumns: `repeat(${row.length}, minmax(0, 1fr))`,
              }}
            >
              {row.map((glyph) => (
                <button
                  key={glyph}
                  type="button"
                  onClick={() => onTapText(glyph)}
                  className={`${keyBaseClass} font-arabi-malayalam text-xl sm:text-2xl font-bold text-[var(--text-primary)]`}
                >
                  {glyph}
                </button>
              ))}
            </div>
          ))}
        </div>
      ) : (
        <div className="space-y-1.5">
          {/* Tanween & Quranic Marks */}
          <div className="grid grid-cols-5 gap-1.5">
            {LAYER2_TANWEEN_AND_MARKS.map((item) => (
              <button
                key={item.label}
                type="button"
                onClick={() => onTapDiacritic(item.value)}
                className={`${diacriticClass} font-arabi-malayalam text-xl sm:text-2xl font-bold`}
              >
                {item.label}
              </button>
            ))}
          </div>

          {/* Standard Arabic Letters (ث ح خ ذ ز ص ط ظ ع ف ق ة ى ك أ إ ؤ ئ لا) */}
          <div className="grid grid-cols-7 gap-1.5">
            {LAYER2_ARABIC_LETTERS.map((glyph) => (
              <button
                key={glyph}
                type="button"
                onClick={() => onTapText(glyph)}
                className={`${keyBaseClass} font-arabi-malayalam text-xl sm:text-2xl font-bold text-[var(--text-primary)]`}
              >
                {glyph}
              </button>
            ))}
          </div>

          {/* Arabic-Indic Numerals ٠-٩ */}
          <div className="grid grid-cols-5 sm:grid-cols-10 gap-1.5">
            {LAYER2_NUMERALS.map((digit) => (
              <button
                key={digit}
                type="button"
                onClick={() => onTapText(digit)}
                className={`${keyBaseClass} font-arabi-malayalam text-lg sm:text-xl font-bold text-[var(--text-primary)]`}
              >
                {digit}
              </button>
            ))}
          </div>
        </div>
      )}

      {/* Bottom Utility Control Row */}
      <div className="grid grid-cols-12 gap-1.5 pt-0.5">
        <button
          type="button"
          onClick={() => setLayer2((v) => !v)}
          className={`col-span-3 sm:col-span-2 min-h-[44px] rounded-xl border px-2 flex items-center justify-center gap-1.5 text-xs sm:text-sm font-bold transition cursor-pointer ${
            layer2
              ? 'border-amber-500 bg-amber-500/20 text-amber-800 dark:text-amber-200'
              : 'border-[var(--border-color)] bg-[var(--bg-card)] text-[var(--emerald-primary)] hover:bg-[var(--bg-subtle)]'
          }`}
        >
          <Globe2 className="w-4 h-4 shrink-0" />
          <span className="font-arabi-malayalam text-base">
            {layer2 ? 'عربي-مل' : 'عربي'}
          </span>
        </button>

        <button
          type="button"
          onClick={() => onTapText('،')}
          className={`${keyBaseClass} col-span-1 font-arabi-malayalam text-xl font-bold text-[var(--text-primary)]`}
          aria-label="Arabic Comma"
        >
          ،
        </button>

        <button
          type="button"
          onClick={onSpace}
          className={`${keyBaseClass} col-span-4 sm:col-span-5 gap-1.5 text-xs font-bold text-[var(--text-secondary)]`}
          aria-label="Space"
        >
          <Space className="w-4 h-4" />
        </button>

        <button
          type="button"
          onClick={() => onTapText('؟')}
          className={`${keyBaseClass} col-span-1 font-arabi-malayalam text-xl font-bold text-[var(--text-primary)]`}
          aria-label="Arabic Question Mark"
        >
          ؟
        </button>

        <button
          type="button"
          onClick={onBackspace}
          className="col-span-2 sm:col-span-2 min-h-[44px] rounded-xl border border-rose-500/30 bg-rose-500/10 hover:bg-rose-500/20 text-rose-700 dark:text-rose-300 flex items-center justify-center active:scale-[0.97] transition cursor-pointer"
          aria-label="Backspace"
        >
          <Delete className="w-4 h-4" />
        </button>

        <button
          type="button"
          onClick={onEnter}
          className="col-span-1 min-h-[44px] rounded-xl border border-emerald-600/40 bg-emerald-600 text-white hover:bg-emerald-700 flex items-center justify-center active:scale-[0.97] transition cursor-pointer"
          aria-label="Enter"
        >
          <CornerDownLeft className="w-4 h-4" />
        </button>
      </div>
    </div>
  );
}
