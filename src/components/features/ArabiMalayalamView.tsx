'use client';

import React, { useMemo, useRef, useState } from 'react';
import {
  ArrowDown,
  ArrowLeft,
  ArrowRight,
  ArrowUp,
  BookOpen,
  Check,
  ChevronDown,
  ChevronUp,
  Copy,
  Download,
  Edit3,
  Eraser,
  Image as ImageIcon,
  Keyboard as KeyboardIcon,
  Languages,
  Minus,
  PenTool,
  Plus,
  Share2,
  Sparkles,
  Target,
} from 'lucide-react';
import { ArabiMalayalamKeyboard } from '@/components/ArabiMalayalamKeyboard';
import { useIbadia } from '@/context/IbadiaProvider';
import {
  backspaceAtCursor,
  getSuggestions,
  manglishToMalayalam,
  smartInsert,
  SuggestionItem,
  transliterateMalayalamToArabiMalayalam,
} from '@/lib/arabiMalayalamEngine';

type StudioMode = 0 | 1 | 2; // 0: Manglish, 1: Malayalam, 2: Keyboard

function joinSplitDraft(
  before: string,
  insert: string,
  after: string
): { text: string; caret: number } {
  if (!insert) {
    return { text: before + after, caret: before.length };
  }
  const needLeftSpace =
    before.length > 0 &&
    !/\s$/.test(before) &&
    !/^[\s،؟.!؛,\n]/.test(insert);
  const leftJoined = needLeftSpace ? `${before} ` : before;

  const needRightSpace =
    after.length > 0 &&
    !/\s$/.test(insert) &&
    !/^[\s،؟.!؛,\n]/.test(after);
  const rightJoined = needRightSpace ? ` ${after}` : after;

  return {
    text: `${leftJoined}${insert}${rightJoined}`,
    caret: leftJoined.length + insert.length,
  };
}

export function ArabiMalayalamView() {
  const { t, openWhiteboardWithText, showToast } = useIbadia();

  const [modeIndex, setModeIndex] = useState<StudioMode>(0);
  const [arabiText, setArabiText] = useState('');
  const [caretPos, setCaretPos] = useState(0);

  const [anchorBefore, setAnchorBefore] = useState('');
  const [anchorAfter, setAnchorAfter] = useState('');
  const [manglishInput, setManglishInput] = useState('');
  const [malayalamInput, setMalayalamInput] = useState('');
  const [malayalamPreview, setMalayalamPreview] = useState('');
  const [activeConvertedInsert, setActiveConvertedInsert] = useState('');
  const [showTypingGuide, setShowTypingGuide] = useState(false);

  const [useArabicIndicDigits, setUseArabicIndicDigits] = useState(true);
  const [useArabicFa, setUseArabicFa] = useState(false);
  const [outputFontSize, setOutputFontSize] = useState(26);
  const [copied, setCopied] = useState(false);
  const [exportingPng, setExportingPng] = useState(false);

  const outputRef = useRef<HTMLTextAreaElement | null>(null);
  const manglishRef = useRef<HTMLTextAreaElement | null>(null);
  const malayalamRef = useRef<HTMLTextAreaElement | null>(null);

  const setOutputWithCaret = (nextText: string, nextCaret: number) => {
    const clamped = Math.max(0, Math.min(nextCaret, nextText.length));
    setArabiText(nextText);
    setCaretPos(clamped);
    requestAnimationFrame(() => {
      const el = outputRef.current;
      if (el && modeIndex === 2) {
        el.focus();
        el.setSelectionRange(clamped, clamped);
      } else if (el) {
        el.setSelectionRange(clamped, clamped);
      }
    });
  };

  const applyManglish = (
    value: string,
    beforeAnchor = anchorBefore,
    afterAnchor = anchorAfter,
    fa = useArabicFa,
    digits = useArabicIndicDigits
  ) => {
    const ml = manglishToMalayalam(value);
    const arabi = transliterateMalayalamToArabiMalayalam(ml, {
      useArabicFa: fa,
      useArabicIndicDigits: digits,
    });
    const joined = joinSplitDraft(beforeAnchor, arabi, afterAnchor);
    setManglishInput(value);
    setMalayalamPreview(ml);
    setActiveConvertedInsert(arabi);
    setOutputWithCaret(joined.text, joined.caret);
  };

  const applyMalayalam = (
    value: string,
    beforeAnchor = anchorBefore,
    afterAnchor = anchorAfter,
    fa = useArabicFa,
    digits = useArabicIndicDigits
  ) => {
    const arabi = transliterateMalayalamToArabiMalayalam(value, {
      useArabicFa: fa,
      useArabicIndicDigits: digits,
    });
    const joined = joinSplitDraft(beforeAnchor, arabi, afterAnchor);
    setMalayalamInput(value);
    setMalayalamPreview('');
    setActiveConvertedInsert(arabi);
    setOutputWithCaret(joined.text, joined.caret);
  };

  const handleToggleDigits = () => {
    const next = !useArabicIndicDigits;
    setUseArabicIndicDigits(next);
    if (modeIndex === 0 && manglishInput) {
      applyManglish(manglishInput, anchorBefore, anchorAfter, useArabicFa, next);
    } else if (modeIndex === 1 && malayalamInput) {
      applyMalayalam(malayalamInput, anchorBefore, anchorAfter, useArabicFa, next);
    }
  };

  const handleToggleFa = () => {
    const next = !useArabicFa;
    setUseArabicFa(next);
    if (modeIndex === 0 && manglishInput) {
      applyManglish(
        manglishInput,
        anchorBefore,
        anchorAfter,
        next,
        useArabicIndicDigits
      );
    } else if (modeIndex === 1 && malayalamInput) {
      applyMalayalam(
        malayalamInput,
        anchorBefore,
        anchorAfter,
        next,
        useArabicIndicDigits
      );
    }
  };

  const handleOutputClickOrSelect = () => {
    const el = outputRef.current;
    if (!el) return;
    const pos =
      typeof el.selectionStart === 'number' ? el.selectionStart : arabiText.length;
    setCaretPos(pos);

    if (modeIndex !== 2) {
      setAnchorBefore(arabiText.slice(0, pos));
      setAnchorAfter(arabiText.slice(pos));
      setActiveConvertedInsert('');
      setMalayalamPreview('');
      setManglishInput('');
      setMalayalamInput('');
      requestAnimationFrame(() => {
        if (modeIndex === 0) manglishRef.current?.focus();
        else malayalamRef.current?.focus();
      });
    }
  };

  const handleModeChange = (nextMode: StudioMode) => {
    if (nextMode === modeIndex) return;
    const clamped = Math.max(0, Math.min(caretPos, arabiText.length));
    setModeIndex(nextMode);
    if (nextMode !== 2) {
      setAnchorBefore(arabiText.slice(0, clamped));
      setAnchorAfter(arabiText.slice(clamped));
      setActiveConvertedInsert('');
      setMalayalamPreview('');
      setManglishInput('');
      setMalayalamInput('');
    }
    requestAnimationFrame(() => {
      if (nextMode === 0) manglishRef.current?.focus();
      else if (nextMode === 1) malayalamRef.current?.focus();
      else outputRef.current?.focus();
    });
  };

  const suggestions = useMemo<SuggestionItem[]>(() => {
    let basis = '';
    if (modeIndex === 0) {
      basis = manglishInput
        ? manglishInput
        : anchorBefore.trim()
          ? `${anchorBefore.trimEnd()} `
          : '';
    } else if (modeIndex === 1) {
      basis = malayalamInput
        ? malayalamInput
        : anchorBefore.trim()
          ? `${anchorBefore.trimEnd()} `
          : '';
    } else {
      basis = arabiText.slice(0, Math.max(0, Math.min(caretPos, arabiText.length)));
    }
    return getSuggestions({
      inputText: basis,
      modeIndex,
      useArabicFa,
      useArabicIndicDigits,
    });
  }, [
    modeIndex,
    manglishInput,
    malayalamInput,
    anchorBefore,
    arabiText,
    caretPos,
    useArabicFa,
    useArabicIndicDigits,
  ]);

  const handleSelectSuggestion = (item: SuggestionItem) => {
    if (modeIndex === 0) {
      let next: string;
      if (!manglishInput.trim() || /\s$/.test(manglishInput)) {
        next = `${manglishInput}${item.manglish} `;
      } else {
        const m = /^(.*\s)\S+$/s.exec(manglishInput);
        next = m ? `${m[1]}${item.manglish} ` : `${item.manglish} `;
      }
      applyManglish(next);
      requestAnimationFrame(() => manglishRef.current?.focus());
      return;
    }

    if (modeIndex === 1) {
      let next: string;
      if (!malayalamInput.trim() || /\s$/.test(malayalamInput)) {
        next = `${malayalamInput}${item.malayalam} `;
      } else {
        const m = /^(.*\s)\S+$/s.exec(malayalamInput);
        next = m ? `${m[1]}${item.malayalam} ` : `${item.malayalam} `;
      }
      applyMalayalam(next);
      requestAnimationFrame(() => malayalamRef.current?.focus());
      return;
    }

    const pos = Math.max(0, Math.min(caretPos, arabiText.length));
    const before = arabiText.slice(0, pos);
    const after = arabiText.slice(pos);
    let wordStart = before.length;
    if (before.length > 0 && !/\s$/.test(before)) {
      while (wordStart > 0 && !/\s/.test(before[wordStart - 1])) {
        wordStart--;
      }
    }
    const prefix = before.slice(0, wordStart);
    const insertion = `${item.arabi} `;
    setOutputWithCaret(`${prefix}${insertion}${after}`, prefix.length + insertion.length);
  };

  const getOutputSelectionRange = () => {
    const el = outputRef.current;
    if (el && modeIndex === 2 && typeof el.selectionStart === 'number') {
      return {
        start: el.selectionStart,
        end: el.selectionEnd ?? el.selectionStart,
      };
    }
    const clamped = Math.max(0, Math.min(caretPos, arabiText.length));
    return { start: clamped, end: clamped };
  };

  const handleKeyboardKey = (value: string) => {
    const { start, end } = getOutputSelectionRange();
    const res = smartInsert(arabiText, start, end, value);
    setOutputWithCaret(res.text, res.cursorPos);
  };

  const handleKeyboardBackspace = () => {
    const { start, end } = getOutputSelectionRange();
    if (start !== end) {
      const next = arabiText.slice(0, start) + arabiText.slice(end);
      setOutputWithCaret(next, start);
      return;
    }
    const res = backspaceAtCursor(arabiText, start);
    setOutputWithCaret(res.text, res.cursorPos);
  };

  const moveCursor = (deltaX: number, deltaY: number) => {
    let pos = Math.max(0, Math.min(caretPos, arabiText.length));
    if (deltaX !== 0) {
      pos = Math.max(0, Math.min(arabiText.length, pos + deltaX));
    } else if (deltaY !== 0) {
      const lineStarts: number[] = [0];
      for (let i = 0; i < arabiText.length; i++) {
        if (arabiText.charCodeAt(i) === 0x0a) lineStarts.push(i + 1);
      }
      let curLine = 0;
      for (let i = 0; i < lineStarts.length; i++) {
        if (lineStarts[i] <= pos) curLine = i;
      }
      const col = pos - lineStarts[curLine];
      const targetLine = Math.max(
        0,
        Math.min(lineStarts.length - 1, curLine + deltaY)
      );
      const targetStart = lineStarts[targetLine];
      const targetEnd =
        targetLine + 1 < lineStarts.length
          ? lineStarts[targetLine + 1] - 1
          : arabiText.length;
      const targetLen = Math.max(0, targetEnd - targetStart);
      pos = targetStart + Math.min(col, targetLen);
    }

    if (modeIndex !== 2) {
      setAnchorBefore(arabiText.slice(0, pos));
      setAnchorAfter(arabiText.slice(pos));
      setActiveConvertedInsert('');
      setMalayalamPreview('');
      setManglishInput('');
      setMalayalamInput('');
    }
    setOutputWithCaret(arabiText, pos);
  };

  const handleClear = () => {
    setAnchorBefore('');
    setAnchorAfter('');
    setActiveConvertedInsert('');
    setMalayalamPreview('');
    setManglishInput('');
    setMalayalamInput('');
    setOutputWithCaret('', 0);
  };

  const handleCopy = async (value: string, toastMsg: string) => {
    const trimmed = value.trim();
    if (!trimmed) return;
    try {
      await navigator.clipboard.writeText(trimmed);
      setCopied(true);
      showToast(toastMsg);
      setTimeout(() => setCopied(false), 1800);
    } catch {
      showToast(toastMsg);
    }
  };

  const handleShareText = async () => {
    const am = arabiText.trim();
    if (!am) return;
    const ml = (malayalamPreview || malayalamInput).trim();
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
    await handleCopy(combined, t.arabiMalayalamCopied);
  };

  const renderCardPngBlob = async (): Promise<Blob | null> => {
    const am = arabiText.trim();
    const ml = (malayalamPreview || malayalamInput).trim();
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

    const computedAmiri = getComputedStyle(document.documentElement)
      .getPropertyValue('--font-amiri')
      .trim();
    const computedNaskh = getComputedStyle(document.documentElement)
      .getPropertyValue('--font-noto-naskh')
      .trim();
    const amFont = `700 54px ${computedAmiri || '"Amiri"'}, ${computedNaskh || '"Noto Naskh Arabic"'}, "Scheherazade New", serif`;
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

    ctx.fillStyle = '#f4f9f6';
    ctx.fillRect(0, 0, width, height);

    ctx.fillStyle = '#ffffff';
    ctx.strokeStyle = '#b7dec8';
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.roundRect(32, 32, width - 64, height - 64, 28);
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = '#047857';
    ctx.font = '700 24px system-ui, sans-serif';
    ctx.textAlign = 'left';
    ctx.direction = 'ltr';
    ctx.fillText('Ibadia · Arabi-Malayalam Studio', padX, 94);

    ctx.strokeStyle = '#e2ebe6';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(padX, 118);
    ctx.lineTo(width - padX, 118);
    ctx.stroke();

    let y = 196;
    ctx.fillStyle = '#064e3b';
    ctx.font = amFont;
    ctx.textAlign = 'right';
    ctx.direction = 'rtl';
    for (const line of amLines) {
      ctx.fillText(line, width - padX, y);
      y += amLineHeight;
    }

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
    if (!arabiText.trim() || exportingPng) return;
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
            // Fall through to download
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

  const hasOutput = arabiText.trim().length > 0;
  const showSpotReview = modeIndex !== 2 && arabiText.length > 0;
  const beforeTail =
    anchorBefore.length > 18 ? `…${anchorBefore.slice(-18)}` : anchorBefore;
  const afterHead =
    anchorAfter.length > 18 ? `${anchorAfter.slice(0, 18)}…` : anchorAfter;

  return (
    <div className="mx-auto max-w-6xl px-3 sm:px-4 pb-28 space-y-3">
      {/* Top Options, Font Stepper & Ibadia Export Actions */}
      <div className="flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] px-3 py-2 shadow-xs">
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={handleToggleDigits}
            className={`min-h-[38px] rounded-xl border px-3 py-1.5 text-xs font-bold transition cursor-pointer ${
              useArabicIndicDigits
                ? 'border-emerald-600 bg-emerald-600/12 text-[var(--emerald-primary)]'
                : 'border-[var(--border-color)] bg-[var(--bg-elevated)] text-[var(--text-secondary)]'
            }`}
          >
            {t.arabiMalayalamDigitsToggle}
          </button>

          <button
            type="button"
            onClick={handleToggleFa}
            className={`min-h-[38px] rounded-xl border px-3 py-1.5 text-xs font-bold transition cursor-pointer ${
              useArabicFa
                ? 'border-emerald-600 bg-emerald-600/12 text-[var(--emerald-primary)]'
                : 'border-[var(--border-color)] bg-[var(--bg-elevated)] text-[var(--text-secondary)]'
            }`}
          >
            {t.arabiMalayalamFaToggle}
          </button>

          <div className="inline-flex items-center rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)] px-1 py-0.5">
            <button
              type="button"
              onClick={() => setOutputFontSize((s) => Math.max(18, s - 2))}
              disabled={outputFontSize <= 18}
              className="w-8 h-8 rounded-lg flex items-center justify-center text-[var(--text-primary)] disabled:opacity-35 hover:bg-[var(--bg-card)] cursor-pointer"
              aria-label="Decrease font size"
            >
              <Minus className="w-4 h-4" />
            </button>
            <span className="px-2 text-xs font-extrabold tabular-nums">
              {outputFontSize}px
            </span>
            <button
              type="button"
              onClick={() => setOutputFontSize((s) => Math.min(44, s + 2))}
              disabled={outputFontSize >= 44}
              className="w-8 h-8 rounded-lg flex items-center justify-center text-[var(--text-primary)] disabled:opacity-35 hover:bg-[var(--bg-card)] cursor-pointer"
              aria-label="Increase font size"
            >
              <Plus className="w-4 h-4" />
            </button>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-1.5">
          <button
            type="button"
            disabled={!hasOutput}
            onClick={() => openWhiteboardWithText(arabiText)}
            className="min-h-[38px] inline-flex items-center gap-1.5 rounded-xl border border-emerald-600/35 bg-emerald-500/10 px-3 py-1.5 text-xs font-bold text-[var(--emerald-primary)] hover:bg-emerald-500/20 disabled:opacity-40 cursor-pointer"
          >
            <PenTool className="w-3.5 h-3.5" />
            <span>{t.arabiMalayalamSendWhiteboard}</span>
          </button>

          <button
            type="button"
            disabled={!hasOutput || exportingPng}
            onClick={() => handleExportPng(false)}
            className="min-h-[38px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)] px-2.5 py-1.5 text-xs font-bold text-[var(--text-primary)] hover:bg-[var(--bg-subtle)] disabled:opacity-40 cursor-pointer"
          >
            <Download className="w-3.5 h-3.5" />
            <span>{t.arabiMalayalamSavePng}</span>
          </button>

          <button
            type="button"
            disabled={!hasOutput || exportingPng}
            onClick={() => handleExportPng(true)}
            className="min-h-[38px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)] px-2.5 py-1.5 text-xs font-bold text-[var(--text-primary)] hover:bg-[var(--bg-subtle)] disabled:opacity-40 cursor-pointer"
          >
            <ImageIcon className="w-3.5 h-3.5" />
            <span>{t.arabiMalayalamSharePng}</span>
          </button>

          <button
            type="button"
            disabled={!hasOutput}
            onClick={handleShareText}
            className="min-h-[38px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)] px-2.5 py-1.5 text-xs font-bold text-[var(--text-primary)] hover:bg-[var(--bg-subtle)] disabled:opacity-40 cursor-pointer"
          >
            <Share2 className="w-3.5 h-3.5" />
            <span>{t.arabiMalayalamShareText}</span>
          </button>
        </div>
      </div>

      {/* Studio Responsive Grid: Wide (5:7 Split) / Compact (Stacked) */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-3.5 items-start">
        {/* Left/Top 5 Columns: Output Studio Card + Live Suggestions */}
        <div className="lg:col-span-5 space-y-2.5">
          <section className="rounded-2xl border border-emerald-600/30 bg-[var(--bg-card)] p-3.5 shadow-sm space-y-2.5">
            <div className="flex items-center justify-between gap-2">
              <div className="flex items-center gap-1.5 text-xs font-extrabold text-[var(--emerald-primary)]">
                <Sparkles className="w-4 h-4 shrink-0" />
                <span>Arabi-Malayalam Output (RTL)</span>
              </div>

              <div className="flex items-center gap-1">
                <button
                  type="button"
                  disabled={!hasOutput}
                  onClick={() => handleCopy(arabiText, t.arabiMalayalamCopied)}
                  className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-xs font-bold text-[var(--emerald-primary)] hover:bg-emerald-500/10 disabled:opacity-40 cursor-pointer"
                >
                  {copied ? (
                    <Check className="w-3.5 h-3.5" />
                  ) : (
                    <Copy className="w-3.5 h-3.5" />
                  )}
                  <span>{t.arabiMalayalamCopyBtn}</span>
                </button>
                <button
                  type="button"
                  disabled={!arabiText && !manglishInput && !malayalamInput}
                  onClick={handleClear}
                  className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-xs font-bold text-rose-600 dark:text-rose-400 hover:bg-rose-500/10 disabled:opacity-40 cursor-pointer"
                >
                  <Eraser className="w-3.5 h-3.5" />
                  <span>{t.arabiMalayalamClearBtn}</span>
                </button>
              </div>
            </div>

            <textarea
              ref={outputRef}
              dir="rtl"
              rows={3}
              readOnly={modeIndex !== 2}
              value={arabiText}
              onClick={handleOutputClickOrSelect}
              onKeyUp={handleOutputClickOrSelect}
              onChange={(e) => {
                if (modeIndex === 2) {
                  setArabiText(e.target.value);
                  setCaretPos(e.target.selectionStart ?? e.target.value.length);
                }
              }}
              placeholder="അറബി-മലയാളം ഇവിടെ കാണാം..."
              style={{ fontSize: `${outputFontSize}px` }}
              className="w-full rounded-xl border border-[var(--border-color)] bg-[var(--bg-page)] px-3 py-2.5 font-arabi-malayalam font-bold leading-[1.5] text-right text-[var(--text-primary)] placeholder:text-base placeholder:font-sans placeholder:text-[var(--text-muted)] focus:outline-none focus:ring-2 focus:ring-emerald-600/30 resize-y"
            />

            {showSpotReview && (
              <div className="rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)] px-2.5 py-2 space-y-1">
                <div className="flex items-center gap-1 text-[10px] font-extrabold tracking-wider text-[var(--emerald-primary)]">
                  <Target className="w-3 h-3" />
                  <span>OUTPUT SPOT REVIEW</span>
                </div>
                <div
                  dir="rtl"
                  className="flex items-center gap-1.5 overflow-x-auto whitespace-nowrap pb-0.5"
                >
                  {beforeTail && (
                    <span className="font-arabi-malayalam text-base font-semibold text-[var(--text-secondary)]">
                      {beforeTail}
                    </span>
                  )}
                  <span className="inline-flex items-center rounded-md border border-emerald-600/45 bg-emerald-500/15 px-2 py-0.5 font-arabi-malayalam text-base font-bold text-[var(--emerald-primary)]">
                    {activeConvertedInsert || '|'}
                  </span>
                  {afterHead && (
                    <span className="font-arabi-malayalam text-base font-semibold text-[var(--text-secondary)]">
                      {afterHead}
                    </span>
                  )}
                </div>
              </div>
            )}

            {/* Cursor Indicator & 4-Way RTL Arrow Navigation Bar */}
            <div className="flex items-center justify-between gap-2 pt-0.5">
              <span className="text-[11px] font-bold text-[var(--text-muted)] tabular-nums">
                Cursor {caretPos}/{arabiText.length}
              </span>

              <div className="flex items-center gap-1">
                <button
                  type="button"
                  onClick={() => moveCursor(1, 0)}
                  title="Forward (RTL ←)"
                  className="w-8 h-8 rounded-lg border border-[var(--border-color)] bg-[var(--bg-elevated)] hover:bg-[var(--bg-subtle)] flex items-center justify-center text-[var(--text-primary)] cursor-pointer"
                >
                  <ArrowLeft className="w-4 h-4" />
                </button>
                <button
                  type="button"
                  onClick={() => moveCursor(0, -1)}
                  title="Previous line"
                  className="w-8 h-8 rounded-lg border border-[var(--border-color)] bg-[var(--bg-elevated)] hover:bg-[var(--bg-subtle)] flex items-center justify-center text-[var(--text-primary)] cursor-pointer"
                >
                  <ArrowUp className="w-4 h-4" />
                </button>
                <button
                  type="button"
                  onClick={() => moveCursor(0, 1)}
                  title="Next line"
                  className="w-8 h-8 rounded-lg border border-[var(--border-color)] bg-[var(--bg-elevated)] hover:bg-[var(--bg-subtle)] flex items-center justify-center text-[var(--text-primary)] cursor-pointer"
                >
                  <ArrowDown className="w-4 h-4" />
                </button>
                <button
                  type="button"
                  onClick={() => moveCursor(-1, 0)}
                  title="Back (RTL →)"
                  className="w-8 h-8 rounded-lg border border-[var(--border-color)] bg-[var(--bg-elevated)] hover:bg-[var(--bg-subtle)] flex items-center justify-center text-[var(--text-primary)] cursor-pointer"
                >
                  <ArrowRight className="w-4 h-4" />
                </button>
              </div>
            </div>
          </section>

          {/* Live Suggestions Strip */}
          {suggestions.length > 0 && (
            <div className="flex items-center gap-1.5 overflow-x-auto pb-1">
              {suggestions.map((item) => (
                <button
                  key={`${item.arabi}-${item.malayalam}`}
                  type="button"
                  onClick={() => handleSelectSuggestion(item)}
                  className={`shrink-0 h-11 rounded-xl border px-3 inline-flex items-center gap-2 transition cursor-pointer ${
                    item.isLiveWord
                      ? 'border-emerald-600/50 bg-emerald-500/12 text-[var(--emerald-primary)]'
                      : 'border-[var(--border-color)] bg-[var(--bg-card)] hover:bg-[var(--bg-elevated)] text-[var(--text-primary)]'
                  }`}
                >
                  <span
                    dir="rtl"
                    className="font-arabi-malayalam text-base font-bold leading-none"
                  >
                    {item.arabi}
                  </span>
                  <span className="font-malayalam text-[11px] font-semibold text-[var(--text-muted)]">
                    {item.malayalam}
                  </span>
                </button>
              ))}
            </div>
          )}
        </div>

        {/* Right/Bottom 7 Columns: 3-Mode Selector & Active Input Panel */}
        <div className="lg:col-span-7 space-y-2.5">
          {/* 3-Mode Segmented Control */}
          <div className="grid grid-cols-3 gap-1.5 rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-1 shadow-xs">
            <button
              type="button"
              onClick={() => handleModeChange(0)}
              className={`min-h-[40px] rounded-xl px-2 flex items-center justify-center gap-1.5 text-xs sm:text-sm font-bold transition cursor-pointer ${
                modeIndex === 0
                  ? 'bg-[var(--emerald-primary)] text-white shadow-xs'
                  : 'text-[var(--text-secondary)] hover:bg-[var(--bg-elevated)]'
              }`}
            >
              <Languages className="w-4 h-4 shrink-0" />
              <span>Manglish</span>
            </button>
            <button
              type="button"
              onClick={() => handleModeChange(1)}
              className={`min-h-[40px] rounded-xl px-2 flex items-center justify-center gap-1.5 text-xs sm:text-sm font-bold transition cursor-pointer ${
                modeIndex === 1
                  ? 'bg-[var(--emerald-primary)] text-white shadow-xs'
                  : 'text-[var(--text-secondary)] hover:bg-[var(--bg-elevated)]'
              }`}
            >
              <Edit3 className="w-4 h-4 shrink-0" />
              <span>Malayalam</span>
            </button>
            <button
              type="button"
              onClick={() => handleModeChange(2)}
              className={`min-h-[40px] rounded-xl px-2 flex items-center justify-center gap-1.5 text-xs sm:text-sm font-bold transition cursor-pointer ${
                modeIndex === 2
                  ? 'bg-[var(--emerald-primary)] text-white shadow-xs'
                  : 'text-[var(--text-secondary)] hover:bg-[var(--bg-elevated)]'
              }`}
            >
              <KeyboardIcon className="w-4 h-4 shrink-0" />
              <span>Keyboard</span>
            </button>
          </div>

          {/* Mode 0: Manglish + Live Malayalam Preview + Typing Guide */}
          {modeIndex === 0 && (
            <section className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-3.5 shadow-sm space-y-2.5">
              <textarea
                ref={manglishRef}
                dir="ltr"
                rows={3}
                value={manglishInput}
                onChange={(e) => applyManglish(e.target.value)}
                placeholder="Type Manglish (e.g. assalamu alaikum, ente keralam)..."
                className="w-full rounded-xl border border-[var(--border-color)] bg-[var(--bg-page)] px-3 py-2.5 text-sm sm:text-base text-[var(--text-primary)] placeholder:text-[var(--text-muted)] focus:outline-none focus:ring-2 focus:ring-emerald-600/30 resize-y"
              />

              <div className="rounded-xl border border-[var(--border-color)] bg-[var(--bg-elevated)] px-3 py-2 flex items-center justify-between gap-2">
                <div className="min-w-0 space-y-0.5">
                  <p className="text-[10px] font-extrabold tracking-wider text-[var(--emerald-primary)]">
                    MALAYALAM PREVIEW
                  </p>
                  <p className="font-malayalam text-base font-medium text-[var(--text-primary)] break-words">
                    {malayalamPreview || 'മലയാളം പ്രിവ്യൂ ഇവിടെ കാണാം...'}
                  </p>
                </div>
                <button
                  type="button"
                  disabled={!malayalamPreview.trim()}
                  onClick={() =>
                    handleCopy(malayalamPreview, 'Malayalam preview copied')
                  }
                  className="shrink-0 w-9 h-9 rounded-lg border border-[var(--border-color)] bg-[var(--bg-card)] hover:bg-[var(--bg-subtle)] flex items-center justify-center text-[var(--text-primary)] disabled:opacity-35 cursor-pointer"
                  title="Copy Malayalam Preview"
                >
                  <Copy className="w-4 h-4" />
                </button>
              </div>

              <div className="rounded-xl border border-[var(--border-color)] bg-[var(--bg-page)] overflow-hidden">
                <button
                  type="button"
                  onClick={() => setShowTypingGuide((v) => !v)}
                  className="w-full px-3 py-2.5 flex items-center justify-between gap-2 text-xs font-bold text-[var(--text-primary)] hover:bg-[var(--bg-elevated)] cursor-pointer"
                >
                  <span className="inline-flex items-center gap-2">
                    <BookOpen className="w-4 h-4 text-[var(--emerald-primary)]" />
                    <span>Typing Guide (Manglish Phonetics)</span>
                  </span>
                  {showTypingGuide ? (
                    <ChevronUp className="w-4 h-4 text-[var(--text-muted)]" />
                  ) : (
                    <ChevronDown className="w-4 h-4 text-[var(--text-muted)]" />
                  )}
                </button>
                {showTypingGuide && (
                  <div className="px-3 pb-3 pt-1 font-malayalam text-xs leading-relaxed text-[var(--text-secondary)] space-y-1 border-t border-[var(--border-color)]">
                    <p>
                      Vowels: a അ · aa/A ആ · i ഇ · ee/ii/I ഈ · u ഉ · oo/uu/U ഊ · e എ · ae/E ഏ · ai ഐ · o ഒ · O ഓ · au/ou ഔ
                    </p>
                    <p>
                      Aspirates: kh ഖ · gh ഘ · ch ച · chh ഛ · jh ഝ · Th ഠ · Dh ഢ · th ത · dh ധ · ph ഫ · bh ഭ
                    </p>
                    <p>
                      Retroflex &amp; Specials: T ട · D ഡ · N ണ · L ള · R റ · zh ഴ · nj ഞ · ng ങ · ntr ന്റ · ksh ക്ഷ · H ഃ
                    </p>
                    <p>
                      Tip: Double consonants for shadda (kk, pp, mm, ll, tt → റ്റ).
                    </p>
                  </div>
                )}
              </div>
            </section>
          )}

          {/* Mode 1: Direct Malayalam Input */}
          {modeIndex === 1 && (
            <section className="rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-3.5 shadow-sm space-y-2">
              <label
                htmlFor="studio-ml-direct"
                className="text-xs font-extrabold text-[var(--emerald-primary)]"
              >
                Direct Malayalam Input
              </label>
              <textarea
                id="studio-ml-direct"
                ref={malayalamRef}
                dir="ltr"
                rows={6}
                value={malayalamInput}
                onChange={(e) => applyMalayalam(e.target.value)}
                placeholder="മലയാളം നേരിട്ട് ടൈപ്പ് ചെയ്യുകയോ പേസ്റ്റ് ചെയ്യുകയോ ചെയ്യുക..."
                className="w-full rounded-xl border border-[var(--border-color)] bg-[var(--bg-page)] px-3 py-2.5 font-malayalam text-base leading-relaxed text-[var(--text-primary)] placeholder:text-[var(--text-muted)] focus:outline-none focus:ring-2 focus:ring-emerald-600/30 resize-y"
              />
            </section>
          )}

          {/* Mode 2: 7-Row + ?123 Arabi-Malayalam Keyboard */}
          {modeIndex === 2 && (
            <ArabiMalayalamKeyboard
              onKey={handleKeyboardKey}
              onBackspace={handleKeyboardBackspace}
              onSpace={() => handleKeyboardKey(' ')}
              onReturn={() => handleKeyboardKey('\n')}
            />
          )}
        </div>
      </div>
    </div>
  );
}
