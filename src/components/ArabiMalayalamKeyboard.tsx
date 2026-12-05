'use client';

import React, { useState } from 'react';
import { CornerDownLeft, Delete, Space } from 'lucide-react';
import {
  isCombiningString,
  NUMERIC_SYMBOL_ROWS,
  STUDIO_KEYBOARD_ROWS,
} from '@/lib/arabiMalayalamEngine';

interface ArabiMalayalamKeyboardProps {
  onKey?: (value: string) => void;
  onTapDiacritic?: (mark: string) => void;
  onTapText?: (text: string) => void;
  onBackspace: () => void;
  onSpace: () => void;
  onReturn?: () => void;
  onEnter?: () => void;
}

export function ArabiMalayalamKeyboard({
  onKey,
  onTapDiacritic,
  onTapText,
  onBackspace,
  onSpace,
  onReturn,
  onEnter,
}: ArabiMalayalamKeyboardProps) {
  const [symbolsLayer, setSymbolsLayer] = useState(false);

  const handlePressValue = (value: string) => {
    if (onKey) {
      onKey(value);
      return;
    }
    if (isCombiningString(value)) {
      onTapDiacritic?.(value);
    } else {
      onTapText?.(value);
    }
  };

  const handleReturn = () => {
    if (onReturn) {
      onReturn();
    } else {
      onEnter?.();
    }
  };

  const rows = symbolsLayer ? NUMERIC_SYMBOL_ROWS : STUDIO_KEYBOARD_ROWS;

  return (
    <div className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-elevated)] p-2 sm:p-2.5 space-y-2 shadow-sm">
      {/* Top Header & Dedicated Top-Right Backspace */}
      <div className="flex items-center justify-between gap-2 px-1">
        <span className="text-[11px] font-bold tracking-wide text-[var(--text-muted)]">
          {symbolsLayer ? '١٢٣ / Symbols' : 'عربي-مل · 70 Keys'}
        </span>
        <button
          type="button"
          onClick={onBackspace}
          className="h-9 inline-flex items-center gap-1.5 rounded-xl border border-rose-500/30 bg-rose-500/10 hover:bg-rose-500/20 px-3 text-xs font-bold text-rose-700 dark:text-rose-300 active:scale-[0.97] transition cursor-pointer select-none"
          aria-label="Backspace"
        >
          <Delete className="w-4 h-4" />
          <span>Backspace</span>
        </button>
      </div>

      {/* Strictly 10 Keys/Row Grid (RTL for Letters, LTR for ?123 Symbols) */}
      <div dir={symbolsLayer ? 'ltr' : 'rtl'} className="space-y-1.5">
        {rows.map((row, rIdx) => (
          <div key={rIdx} className="grid grid-cols-10 gap-1">
            {row.map((keyDef) => {
              const isAccent = Boolean(keyDef.isDiacritic);
              return (
                <button
                  key={`${rIdx}-${keyDef.label}-${keyDef.value}`}
                  type="button"
                  onClick={() => handlePressValue(keyDef.value)}
                  className={`min-h-[46px] rounded-xl border px-0.5 py-1 flex flex-col items-center justify-center shadow-xs active:scale-[0.96] transition select-none cursor-pointer ${
                    isAccent
                      ? 'border-emerald-600/35 bg-emerald-500/12 hover:bg-emerald-500/22 text-[var(--emerald-primary)]'
                      : 'border-[var(--border-color)] bg-[var(--bg-card)] hover:bg-[var(--bg-subtle)] text-[var(--text-primary)]'
                  }`}
                >
                  <span
                    dir={symbolsLayer ? 'ltr' : 'rtl'}
                    className="font-arabi-malayalam text-lg sm:text-xl font-bold leading-tight"
                  >
                    {keyDef.label}
                  </span>
                  {keyDef.hint && (
                    <span className="font-malayalam text-[9px] sm:text-[10px] font-semibold leading-none text-[var(--text-muted)] truncate max-w-full">
                      {keyDef.hint}
                    </span>
                  )}
                </button>
              );
            })}
          </div>
        ))}
      </div>

      {/* Bottom Utility Row */}
      <div dir="ltr" className="flex items-center gap-1.5 pt-0.5">
        <button
          type="button"
          onClick={() => setSymbolsLayer((v) => !v)}
          className={`min-w-[58px] h-11 rounded-xl border px-2.5 text-xs font-extrabold transition active:scale-[0.97] cursor-pointer select-none ${
            symbolsLayer
              ? 'border-[var(--emerald-primary)] bg-[var(--emerald-primary)] text-white'
              : 'border-[var(--border-color)] bg-[var(--bg-card)] text-[var(--emerald-primary)] hover:bg-[var(--bg-subtle)]'
          }`}
        >
          {symbolsLayer ? 'അ/ع' : '?123'}
        </button>

        <button
          type="button"
          onClick={() => handlePressValue('،')}
          className="w-10 h-11 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] hover:bg-[var(--bg-subtle)] font-arabi-malayalam text-lg font-bold text-[var(--text-primary)] active:scale-[0.97] transition cursor-pointer select-none"
          aria-label="Arabic Comma"
        >
          ،
        </button>

        <button
          type="button"
          onClick={onSpace}
          className="flex-1 h-11 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] hover:bg-[var(--bg-subtle)] flex items-center justify-center gap-1.5 font-malayalam text-xs font-bold text-[var(--text-primary)] active:scale-[0.98] transition cursor-pointer select-none"
          aria-label="Space"
        >
          <Space className="w-4 h-4 text-[var(--text-muted)]" />
          <span>സ്പേസ്</span>
        </button>

        <button
          type="button"
          onClick={() => handlePressValue('.')}
          className="w-10 h-11 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] hover:bg-[var(--bg-subtle)] text-lg font-bold text-[var(--text-primary)] active:scale-[0.97] transition cursor-pointer select-none"
          aria-label="Period"
        >
          .
        </button>

        <button
          type="button"
          onClick={() => handlePressValue('؟')}
          className="w-10 h-11 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] hover:bg-[var(--bg-subtle)] font-arabi-malayalam text-lg font-bold text-[var(--text-primary)] active:scale-[0.97] transition cursor-pointer select-none"
          aria-label="Arabic Question Mark"
        >
          ؟
        </button>

        <button
          type="button"
          onClick={handleReturn}
          className="min-w-[76px] h-11 rounded-xl border border-emerald-600/40 bg-[var(--emerald-primary)] text-white hover:brightness-105 flex items-center justify-center gap-1 px-2.5 text-xs font-bold active:scale-[0.97] transition cursor-pointer select-none"
          aria-label="Return"
        >
          <CornerDownLeft className="w-4 h-4" />
          <span>Return</span>
        </button>
      </div>
    </div>
  );
}
