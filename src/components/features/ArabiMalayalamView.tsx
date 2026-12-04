'use client';

import React, { useRef, useState } from 'react';
import {
  Check,
  Copy,
  Download,
  Eraser,
  Image as ImageIcon,
  Keyboard,
  Minus,
  PenTool,
  Plus,
  RefreshCw,
  Share2,
} from 'lucide-react';
import { ArabiMalayalamKeyboard } from '@/components/ArabiMalayalamKeyboard';
import { useIbadia } from '@/context/IbadiaProvider';
import {
  backspaceAtCursor,
  insertSmartDiacriticAtCursor,
  insertTextAtCursor,
  transliterateMalayalamToArabiMalayalam,
} from '@/lib/arabiMalayalamEngine';

const SAMPLE_PHRASES = [
  'മലയാളം',
  'ദുഃഖം',
  'ഭക്തി',
  'ഖാദിം',
  'ബുദ്ധി',
  'എന്റെ കേരളം',
];

export function ArabiMalayalamView() {
  const { t, openWhiteboardWithText, showToast } = useIbadia();

  const [malayalamText, setMalayalamText] = useState('');
  const [arabiMalayalamText, setArabiMalayalamText] = useState('');
  const [isManuallyEdited, setIsManuallyEdited] = useState(false);
  const [useArabicIndicDigits, setUseArabicIndicDigits] = useState(false);
  const [useArabicFa, setUseArabicFa] = useState(false);
  const [outputFontSize, setOutputFontSize] = useState(28);
  const [showKeyboard, setShowKeyboard] = useState(true);
  const [copied, setCopied] = useState(false);
  const [exportingPng, setExportingPng] = useState(false);

  const amTextareaRef = useRef<HTMLTextAreaElement | null>(null);

  const runTransliterate = (
    nextMl: string,
    digits = useArabicIndicDigits,
    fa = useArabicFa
  ) => {
    const converted = transliterateMalayalamToArabiMalayalam(nextMl, {
      useArabicIndicDigits: digits,
      useArabicFa: fa,
    });
    setArabiMalayalamText(converted);
    setIsManuallyEdited(false);
  };

  const handleMalayalamChange = (nextMl: string) => {
    setMalayalamText(nextMl);
    runTransliterate(nextMl);
  };

  const getCursorPos = () => {
    const el = amTextareaRef.current;
    if (!el || typeof el.selectionStart !== 'number') {
      return arabiMalayalamText.length;
    }
    return el.selectionEnd ?? el.selectionStart;
  };

  const commitAmEdit = (nextText: string, nextCursorPos: number) => {
    setArabiMalayalamText(nextText);
    setIsManuallyEdited(malayalamText.trim().length > 0);
    requestAnimationFrame(() => {
      const el = amTextareaRef.current;
      if (el) {
        el.focus();
        el.setSelectionRange(nextCursorPos, nextCursorPos);
      }
    });
  };

  const handleKeyDiacritic = (mark: string) => {
    const res = insertSmartDiacriticAtCursor(
      arabiMalayalamText,
      getCursorPos(),
      mark
    );
    commitAmEdit(res.text, res.cursorPos);
  };

  const handleKeyText = (txt: string) => {
    const el = amTextareaRef.current;
    if (
      el &&
      typeof el.selectionStart === 'number' &&
      typeof el.selectionEnd === 'number' &&
      el.selectionStart !== el.selectionEnd
    ) {
      const start = el.selectionStart;
      const end = el.selectionEnd;
      const next =
        arabiMalayalamText.slice(0, start) + txt + arabiMalayalamText.slice(end);
      commitAmEdit(next, start + txt.length);
      return;
    }
    const res = insertTextAtCursor(arabiMalayalamText, getCursorPos(), txt);
    commitAmEdit(res.text, res.cursorPos);
  };

  const handleBackspace = () => {
    const el = amTextareaRef.current;
    if (
      el &&
      typeof el.selectionStart === 'number' &&
      typeof el.selectionEnd === 'number' &&
      el.selectionStart !== el.selectionEnd
    ) {
      const start = el.selectionStart;
      const end = el.selectionEnd;
      const next =
        arabiMalayalamText.slice(0, start) + arabiMalayalamText.slice(end);
      commitAmEdit(next, start);
      return;
    }
    const res = backspaceAtCursor(arabiMalayalamText, getCursorPos());
    commitAmEdit(res.text, res.cursorPos);
  };

  const handleClear = () => {
    setMalayalamText('');
    setArabiMalayalamText('');
    setIsManuallyEdited(false);
  };

  const handleCopy = async () => {
    const txt = arabiMalayalamText.trim();
    if (!txt) return;
    try {
      await navigator.clipboard.writeText(txt);
      setCopied(true);
      showToast(t.arabiMalayalamCopied);
      setTimeout(() => setCopied(false), 1800);
    } catch {
      showToast(t.arabiMalayalamCopied);
    }
  };

  const handleShareText = async () => {
    const am = arabiMalayalamText.trim();
    if (!am) return;
    const ml = malayalamText.trim();
    const combined = ml ? `${am}\n\n${ml}` : am;
    if (typeof navigator !== 'undefined' && navigator.share) {
      try {
        await navigator.share({
          title: t.arabiMalayalamTitle,
          text: combined,
        });
        return;
      } catch {
        // Fallback to clipboard copy
      }
    }
    try {
      await navigator.clipboard.writeText(combined);
      showToast(t.arabiMalayalamCopied);
    } catch {
      // ignore
    }
  };

  const renderCardPngBlob = async (): Promise<Blob | null> => {
    const am = arabiMalayalamText.trim();
    const ml = malayalamText.trim();
    if (!am) return null;

    if (typeof document !== 'undefined' && document.fonts?.ready) {
      await document.fonts.ready;
    }

    const width = 1080;
    const padX = 72;
    const maxW = width - padX * 2;
    const measureCanvas = document.createElement('canvas');
    const mCtx = measureCanvas.getContext('2d');
    if (!mCtx) return null;

    const wrapLines = (
      text: string,
      fontSpec: string,
      widthLimit: number
    ): string[] => {
      mCtx.font = fontSpec;
      const paragraphs = text.split('\n');
      const lines: string[] = [];
      for (const para of paragraphs) {
        if (!para) {
          lines.push('');
          continue;
        }
        const words = para.split(/\s+/);
        let cur = '';
        for (const w of words) {
          const cand = cur ? `${cur} ${w}` : w;
          if (mCtx.measureText(cand).width <= widthLimit || !cur) {
            cur = cand;
          } else {
            lines.push(cur);
            cur = w;
          }
        }
        if (cur) lines.push(cur);
      }
      return lines;
    };

    const computedNaskh = getComputedStyle(document.documentElement)
      .getPropertyValue('--font-noto-naskh')
      .trim();
    const amFont = `700 54px ${computedNaskh || '"Noto Naskh Arabic"'}, "Scheherazade New", serif`;
    const mlFont = '500 30px "Noto Sans Malayalam", system-ui, sans-serif';

    const amLines = wrapLines(am, amFont, maxW);
    const mlLines = ml ? wrapLines(ml, mlFont, maxW) : [];

    const amLineHeight = 90;
    const mlLineHeight = 48;
    const height = Math.max(
      520,
      190 +
        amLines.length * amLineHeight +
        (mlLines.length > 0 ? 52 + mlLines.length * mlLineHeight : 0) +
        80
    );

    const canvas = document.createElement('canvas');
    canvas.width = width;
    canvas.height = height;
    const ctx = canvas.getContext('2d');
    if (!ctx) return null;

    // Background & card frame
    ctx.fillStyle = '#f4f9f6';
    ctx.fillRect(0, 0, width, height);

    ctx.fillStyle = '#ffffff';
    ctx.strokeStyle = '#b7dec8';
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.roundRect(32, 32, width - 64, height - 64, 28);
    ctx.fill();
    ctx.stroke();

    // Header
    ctx.fillStyle = '#047857';
    ctx.font = '700 24px system-ui, sans-serif';
    ctx.textAlign = 'left';
    ctx.direction = 'ltr';
    ctx.fillText('Ibadia · Arabi-Malayalam', padX, 94);

    ctx.strokeStyle = '#e2ebe6';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(padX, 118);
    ctx.lineTo(width - padX, 118);
    ctx.stroke();

    // Arabi-Malayalam RTL text
    let y = 196;
    ctx.fillStyle = '#064e3b';
    ctx.font = amFont;
    ctx.textAlign = 'right';
    ctx.direction = 'rtl';
    for (const line of amLines) {
      ctx.fillText(line, width - padX, y);
      y += amLineHeight;
    }

    // Malayalam source text
    if (mlLines.length > 0) {
      ctx.strokeStyle = '#f1f5f9';
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.moveTo(padX, y - 24);
      ctx.lineTo(width - padX, y - 24);
      ctx.stroke();

      y += 28;
      ctx.fillStyle = '#334155';
      ctx.font = mlFont;
      ctx.textAlign = 'left';
      ctx.direction = 'ltr';
      for (const line of mlLines) {
        ctx.fillText(line, padX, y);
        y += mlLineHeight;
      }
    }

    return new Promise((resolve) => canvas.toBlob(resolve, 'image/png'));
  };

  const handleExportPng = async (share: boolean) => {
    if (!arabiMalayalamText.trim() || exportingPng) return;
    setExportingPng(true);
    try {
      const blob = await renderCardPngBlob();
      if (!blob) return;

      if (
        share &&
        typeof navigator !== 'undefined' &&
        navigator.share &&
        typeof File !== 'undefined'
      ) {
        const file = new File([blob], 'ibadia_arabi_malayalam.png', {
          type: 'image/png',
        });
        if (!navigator.canShare || navigator.canShare({ files: [file] })) {
          try {
            await navigator.share({
              title: t.arabiMalayalamTitle,
              files: [file],
            });
            showToast(t.arabiMalayalamPngReady);
            return;
          } catch {
            // Fall through to direct download
          }
        }
      }

      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = 'ibadia_arabi_malayalam.png';
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
      showToast(t.arabiMalayalamPngReady);
    } finally {
      setExportingPng(false);
    }
  };

  const hasOutput = arabiMalayalamText.trim().length > 0;

  return (
    <div className="mx-auto max-w-4xl px-4 pb-28 space-y-3.5">
      {/* Options & Font Size Bar */}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          onClick={() => {
            const next = !useArabicIndicDigits;
            setUseArabicIndicDigits(next);
            if (!isManuallyEdited && malayalamText) {
              runTransliterate(malayalamText, next, useArabicFa);
            }
          }}
          className={`min-h-[40px] rounded-xl border px-3 py-1.5 text-xs font-bold transition cursor-pointer ${
            useArabicIndicDigits
              ? 'border-emerald-600 bg-emerald-600/12 text-[var(--emerald-primary)]'
              : 'border-[var(--border-color)] bg-[var(--bg-card)] text-[var(--text-secondary)]'
          }`}
        >
          {t.arabiMalayalamDigitsToggle}
        </button>

        <button
          type="button"
          onClick={() => {
            const next = !useArabicFa;
            setUseArabicFa(next);
            if (!isManuallyEdited && malayalamText) {
              runTransliterate(malayalamText, useArabicIndicDigits, next);
            }
          }}
          className={`min-h-[40px] rounded-xl border px-3 py-1.5 text-xs font-bold transition cursor-pointer ${
            useArabicFa
              ? 'border-emerald-600 bg-emerald-600/12 text-[var(--emerald-primary)]'
              : 'border-[var(--border-color)] bg-[var(--bg-card)] text-[var(--text-secondary)]'
          }`}
        >
          {t.arabiMalayalamFaToggle}
        </button>

        <div className="inline-flex items-center rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] px-1 py-0.5">
          <button
            type="button"
            onClick={() => setOutputFontSize((s) => Math.max(18, s - 2))}
            disabled={outputFontSize <= 18}
            className="w-8 h-8 rounded-lg flex items-center justify-center text-[var(--text-primary)] disabled:opacity-35 hover:bg-[var(--bg-elevated)] cursor-pointer"
            aria-label="Decrease font size"
          >
            <Minus className="w-4 h-4" />
          </button>
          <span className="px-2 text-xs font-extrabold tabular-nums">
            {outputFontSize}px
          </span>
          <button
            type="button"
            onClick={() => setOutputFontSize((s) => Math.min(46, s + 2))}
            disabled={outputFontSize >= 46}
            className="w-8 h-8 rounded-lg flex items-center justify-center text-[var(--text-primary)] disabled:opacity-35 hover:bg-[var(--bg-elevated)] cursor-pointer"
            aria-label="Increase font size"
          >
            <Plus className="w-4 h-4" />
          </button>
        </div>
      </div>

      {/* Unified Split View: Malayalam Input + Arabi-Malayalam Output */}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
        {/* Malayalam Input Card */}
        <section className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-3.5 shadow-sm flex flex-col gap-2">
          <div className="flex items-center justify-between">
            <label
              htmlFor="ml-source-input"
              className="text-xs font-extrabold uppercase tracking-wide text-[var(--emerald-primary)]"
            >
              {t.arabiMalayalamInputLabel}
            </label>
            {malayalamText && (
              <button
                type="button"
                onClick={handleClear}
                className="text-xs font-bold text-[var(--text-muted)] hover:text-rose-500 cursor-pointer"
              >
                {t.arabiMalayalamClearBtn}
              </button>
            )}
          </div>

          <textarea
            id="ml-source-input"
            dir="ltr"
            rows={4}
            value={malayalamText}
            onChange={(e) => handleMalayalamChange(e.target.value)}
            placeholder={t.arabiMalayalamInputHint}
            className="w-full rounded-xl border border-[var(--border-color)] bg-[var(--bg-page)] px-3 py-2.5 font-malayalam text-base sm:text-lg leading-relaxed text-[var(--text-primary)] placeholder:text-[var(--text-muted)] focus:outline-none focus:ring-2 focus:ring-emerald-600/30 resize-y"
          />

          <div className="flex items-center gap-1.5 overflow-x-auto pb-0.5">
            {SAMPLE_PHRASES.map((phrase) => (
              <button
                key={phrase}
                type="button"
                onClick={() => handleMalayalamChange(phrase)}
                className="shrink-0 min-h-[34px] rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)] px-2.5 py-1 font-malayalam text-xs font-semibold text-[var(--text-primary)] hover:border-emerald-600/40 cursor-pointer"
              >
                {phrase}
              </button>
            ))}
          </div>
        </section>

        {/* Arabi-Malayalam Output Card */}
        <section className="rounded-2xl border border-emerald-600/35 bg-[var(--bg-card)] p-3.5 shadow-sm flex flex-col gap-2">
          <div className="flex items-center justify-between gap-2">
            <label
              htmlFor="am-rtl-output"
              className="text-xs font-extrabold uppercase tracking-wide text-[var(--emerald-primary)]"
            >
              {t.arabiMalayalamOutputLabel}
            </label>
            {isManuallyEdited && malayalamText.trim().length > 0 && (
              <button
                type="button"
                onClick={() => runTransliterate(malayalamText)}
                className="inline-flex items-center gap-1 text-xs font-bold text-[var(--emerald-primary)] hover:underline cursor-pointer"
              >
                <RefreshCw className="w-3.5 h-3.5" />
                <span>{t.arabiMalayalamResync}</span>
              </button>
            )}
          </div>

          <textarea
            id="am-rtl-output"
            ref={amTextareaRef}
            dir="rtl"
            rows={4}
            value={arabiMalayalamText}
            onChange={(e) => {
              setArabiMalayalamText(e.target.value);
              setIsManuallyEdited(malayalamText.trim().length > 0);
            }}
            placeholder={t.arabiMalayalamOutputHint}
            style={{ fontSize: `${outputFontSize}px` }}
            className="w-full rounded-xl border border-[var(--border-color)] bg-[var(--bg-page)] px-3.5 py-3 font-arabi-malayalam font-bold leading-[1.8] text-right text-[var(--text-primary)] placeholder:text-base placeholder:font-sans placeholder:text-[var(--text-muted)] focus:outline-none focus:ring-2 focus:ring-emerald-600/30 resize-y"
          />

          <p className="text-[11px] text-[var(--text-muted)] leading-snug">
            {t.arabiMalayalamSmartHint}
          </p>
        </section>
      </div>

      {/* Productivity Action Bar */}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          disabled={!hasOutput}
          onClick={handleCopy}
          className="min-h-[44px] inline-flex items-center gap-1.5 rounded-xl bg-[var(--emerald-primary)] px-3.5 py-2 text-xs sm:text-sm font-bold text-white shadow-sm hover:brightness-105 disabled:opacity-40 cursor-pointer"
        >
          {copied ? <Check className="w-4 h-4" /> : <Copy className="w-4 h-4" />}
          <span>{t.arabiMalayalamCopyBtn}</span>
        </button>

        <button
          type="button"
          disabled={!hasOutput && !malayalamText}
          onClick={handleClear}
          className="min-h-[44px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] px-3 py-2 text-xs sm:text-sm font-bold text-[var(--text-primary)] hover:bg-[var(--bg-elevated)] disabled:opacity-40 cursor-pointer"
        >
          <Eraser className="w-4 h-4" />
          <span>{t.arabiMalayalamClearBtn}</span>
        </button>

        <button
          type="button"
          disabled={!hasOutput}
          onClick={() => openWhiteboardWithText(arabiMalayalamText)}
          className="min-h-[44px] inline-flex items-center gap-1.5 rounded-xl border border-emerald-600/35 bg-emerald-500/10 px-3.5 py-2 text-xs sm:text-sm font-bold text-[var(--emerald-primary)] hover:bg-emerald-500/20 disabled:opacity-40 cursor-pointer"
        >
          <PenTool className="w-4 h-4" />
          <span>{t.arabiMalayalamSendWhiteboard}</span>
        </button>

        <button
          type="button"
          disabled={!hasOutput || exportingPng}
          onClick={() => handleExportPng(false)}
          className="min-h-[44px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] px-3 py-2 text-xs sm:text-sm font-bold text-[var(--text-primary)] hover:bg-[var(--bg-elevated)] disabled:opacity-40 cursor-pointer"
        >
          <Download className="w-4 h-4" />
          <span>{t.arabiMalayalamSavePng}</span>
        </button>

        <button
          type="button"
          disabled={!hasOutput || exportingPng}
          onClick={() => handleExportPng(true)}
          className="min-h-[44px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] px-3 py-2 text-xs sm:text-sm font-bold text-[var(--text-primary)] hover:bg-[var(--bg-elevated)] disabled:opacity-40 cursor-pointer"
        >
          <ImageIcon className="w-4 h-4" />
          <span>{t.arabiMalayalamSharePng}</span>
        </button>

        <button
          type="button"
          disabled={!hasOutput}
          onClick={handleShareText}
          className="min-h-[44px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] px-3 py-2 text-xs sm:text-sm font-bold text-[var(--text-primary)] hover:bg-[var(--bg-elevated)] disabled:opacity-40 cursor-pointer"
        >
          <Share2 className="w-4 h-4" />
          <span>{t.arabiMalayalamShareText}</span>
        </button>
      </div>

      {/* On-Screen Two-Layer Arabi-Malayalam Keyboard */}
      <div className="space-y-2 pt-1">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-2 text-sm font-extrabold text-[var(--text-primary)]">
            <Keyboard className="w-4 h-4 text-[var(--emerald-primary)]" />
            <span>{t.arabiMalayalamKeyboardTitle}</span>
          </div>
          <button
            type="button"
            onClick={() => setShowKeyboard((v) => !v)}
            className="text-xs font-bold text-[var(--emerald-primary)] hover:underline cursor-pointer"
          >
            {showKeyboard
              ? t.arabiMalayalamHideKeyboard
              : t.arabiMalayalamShowKeyboard}
          </button>
        </div>

        {showKeyboard && (
          <ArabiMalayalamKeyboard
            onTapDiacritic={handleKeyDiacritic}
            onTapText={handleKeyText}
            onBackspace={handleBackspace}
            onSpace={() => handleKeyText(' ')}
            onEnter={() => handleKeyText('\n')}
          />
        )}
      </div>
    </div>
  );
}
