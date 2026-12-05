'use client';

import React, { useEffect, useRef, useState } from 'react';
import {
  Check,
  Copy,
  Delete,
  Download,
  Eraser,
  GripHorizontal,
  Keyboard,
  Loader2,
  Maximize2,
  Minimize2,
  Minus,
  PenTool,
  PencilLine,
  Plus,
  Trash2,
  Undo2,
  X,
} from 'lucide-react';
import { ArabiMalayalamKeyboard } from '@/components/ArabiMalayalamKeyboard';
import { useIbadia } from '@/context/IbadiaProvider';
import {
  backspaceAtCursor,
  insertSmartDiacriticAtCursor,
  insertTextAtCursor,
} from '@/lib/arabiMalayalamEngine';
import {
  attachHandwrittenHarakat,
  isCombiningArabicString,
} from '@/lib/arabicHarakatHelper';

type BoardLang = 'arabiMalayalam' | 'arabic' | 'malayalam' | 'english';
type ToolMode = 'type' | 'draw' | 'handwrite';

interface StrokePointTimed {
  x: number;
  y: number;
  t: number;
}

interface DrawStroke {
  points: StrokePointTimed[];
  color: string;
  width: number;
}

const INK_COLORS = [
  '#0f172a',
  '#047857',
  '#dc2626',
  '#1d4ed8',
  '#b45309',
];

function drawStrokeOnCanvas(
  ctx: CanvasRenderingContext2D,
  s: DrawStroke,
  alpha = 1
) {
  if (s.points.length === 0) return;
  ctx.save();
  ctx.globalAlpha = alpha;
  const first = s.points[0];
  const last = s.points[s.points.length - 1];
  const span = Math.hypot(last.x - first.x, last.y - first.y);
  if (s.points.length === 1 || (s.points.length <= 2 && span < 2.5)) {
    ctx.fillStyle = s.color;
    ctx.beginPath();
    ctx.arc(first.x, first.y, Math.max(2.6, s.width * 0.65), 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
    return;
  }

  ctx.strokeStyle = s.color;
  ctx.lineWidth = s.width;
  ctx.lineCap = 'round';
  ctx.lineJoin = 'round';
  ctx.beginPath();
  ctx.moveTo(first.x, first.y);
  for (let i = 1; i < s.points.length; i++) {
    ctx.lineTo(s.points[i].x, s.points[i].y);
  }
  ctx.stroke();
  ctx.restore();
}

export function WhiteboardView() {
  const { t, whiteboardSeedText, consumeWhiteboardSeed, showToast } = useIbadia();

  const [language, setLanguage] = useState<BoardLang>('arabiMalayalam');
  const [boardText, setBoardText] = useState(() => whiteboardSeedText);
  const [fontSize, setFontSize] = useState(34);
  const [inkColor, setInkColor] = useState(INK_COLORS[0]);
  const [toolMode, setToolMode] = useState<ToolMode>('type');
  const [showKeyboard, setShowKeyboard] = useState(true);
  const [kbMinimized, setKbMinimized] = useState(false);
  const [kbSize, setKbSize] = useState<'S' | 'M' | 'L'>('M');
  const [kbWidthOverride, setKbWidthOverride] = useState<number | null>(null);
  const [kbPos, setKbPos] = useState<{ x: number; y: number } | null>(null);
  const [strokes, setStrokes] = useState<DrawStroke[]>([]);
  const [pendingStrokes, setPendingStrokes] = useState<DrawStroke[]>([]);
  const [isRecognizing, setIsRecognizing] = useState(false);
  const [candidates, setCandidates] = useState<string[]>([]);
  const [lastInsertRange, setLastInsertRange] = useState<{
    start: number;
    end: number;
  } | null>(null);
  const [copied, setCopied] = useState(false);

  const boardContainerRef = useRef<HTMLDivElement | null>(null);
  const floatingKbRef = useRef<HTMLDivElement | null>(null);
  const dragStateRef = useRef<{
    mode: 'move' | 'resize';
    startClientX: number;
    startClientY: number;
    origX: number;
    origY: number;
    origW: number;
  } | null>(null);
  const textareaRef = useRef<HTMLTextAreaElement | null>(null);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const activeStrokeRef = useRef<DrawStroke | null>(null);

  useEffect(() => {
    if (whiteboardSeedText) {
      consumeWhiteboardSeed();
    }
  }, [whiteboardSeedText, consumeWhiteboardSeed]);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    ctx.clearRect(0, 0, canvas.width, canvas.height);
    for (const s of strokes) {
      drawStrokeOnCanvas(ctx, s, 1);
    }
    for (const p of pendingStrokes) {
      drawStrokeOnCanvas(ctx, p, 0.78);
    }
  }, [strokes, pendingStrokes]);

  const isRtl = language === 'arabiMalayalam' || language === 'arabic';

  const getCursorPos = () => {
    const el = textareaRef.current;
    if (!el || typeof el.selectionStart !== 'number') return boardText.length;
    return el.selectionEnd ?? el.selectionStart;
  };

  const commitEdit = (nextText: string, nextCursorPos: number) => {
    setBoardText(nextText);
    requestAnimationFrame(() => {
      const el = textareaRef.current;
      if (el) {
        el.focus();
        el.setSelectionRange(nextCursorPos, nextCursorPos);
      }
    });
  };

  const handleKeyDiacritic = (mark: string) => {
    const res = insertSmartDiacriticAtCursor(boardText, getCursorPos(), mark);
    commitEdit(res.text, res.cursorPos);
  };

  const handleKeyText = (txt: string) => {
    const res = insertTextAtCursor(boardText, getCursorPos(), txt);
    commitEdit(res.text, res.cursorPos);
  };

  const handleBackspace = () => {
    const res = backspaceAtCursor(boardText, getCursorPos());
    commitEdit(res.text, res.cursorPos);
  };

  const pointerPos = (e: React.PointerEvent<HTMLCanvasElement>): StrokePointTimed => {
    const rect = e.currentTarget.getBoundingClientRect();
    const scaleX = e.currentTarget.width / Math.max(1, rect.width);
    const scaleY = e.currentTarget.height / Math.max(1, rect.height);
    return {
      x: (e.clientX - rect.left) * scaleX,
      y: (e.clientY - rect.top) * scaleY,
      t: Date.now(),
    };
  };

  const isCanvasActive = toolMode === 'draw' || toolMode === 'handwrite';

  const handlePointerDown = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (!isCanvasActive) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    const pt = pointerPos(e);
    const stroke: DrawStroke = {
      points: [pt],
      color: toolMode === 'handwrite' ? '#047857' : inkColor,
      width: toolMode === 'handwrite' ? 4.4 : 4,
    };
    activeStrokeRef.current = stroke;

    const canvas = canvasRef.current;
    const ctx = canvas?.getContext('2d');
    if (ctx) {
      drawStrokeOnCanvas(ctx, stroke, toolMode === 'handwrite' ? 0.85 : 1);
    }
  };

  const handlePointerMove = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (!isCanvasActive || !activeStrokeRef.current) return;
    const pt = pointerPos(e);
    activeStrokeRef.current.points.push(pt);

    const canvas = canvasRef.current;
    const ctx = canvas?.getContext('2d');
    if (ctx && activeStrokeRef.current.points.length >= 2) {
      const pts = activeStrokeRef.current.points;
      const a = pts[pts.length - 2];
      const b = pts[pts.length - 1];
      ctx.strokeStyle = activeStrokeRef.current.color;
      ctx.lineWidth = activeStrokeRef.current.width;
      ctx.lineCap = 'round';
      ctx.beginPath();
      ctx.moveTo(a.x, a.y);
      ctx.lineTo(b.x, b.y);
      ctx.stroke();
    }
  };

  const handlePointerUp = () => {
    const finished = activeStrokeRef.current;
    activeStrokeRef.current = null;
    if (!finished || finished.points.length === 0) return;

    const pts = finished.points;
    const isSingleDot =
      pts.length === 1 ||
      Math.hypot(pts[pts.length - 1].x - pts[0].x, pts[pts.length - 1].y - pts[0].y) < 2.2;
    const normalized: DrawStroke = isSingleDot
      ? {
          ...finished,
          points: [
            pts[0],
            { x: pts[0].x + 1.5, y: pts[0].y + 0.3, t: pts[0].t + 15 },
          ],
        }
      : finished;

    if (toolMode === 'handwrite') {
      setPendingStrokes((prev) => [...prev, normalized]);
    } else {
      setStrokes((prev) => [...prev, normalized]);
    }
  };

  const handleConvertHandwriting = async () => {
    if (pendingStrokes.length === 0 || isRecognizing) return;
    setIsRecognizing(true);
    try {
      let minX = Infinity;
      let minY = Infinity;
      let maxX = 0;
      let maxY = 0;
      for (const s of pendingStrokes) {
        for (const p of s.points) {
          if (p.x < minX) minX = p.x;
          if (p.y < minY) minY = p.y;
          if (p.x > maxX) maxX = p.x;
          if (p.y > maxY) maxY = p.y;
        }
      }
      if (!Number.isFinite(minX)) minX = 0;
      if (!Number.isFinite(minY)) minY = 0;

      const offsetX = Math.max(0, minX - 24);
      const offsetY = Math.max(0, minY - 24);
      const boxW = Math.max(240, maxX - offsetX + 48);
      const boxH = Math.max(180, maxY - offsetY + 48);

      const apiLang =
        language === 'malayalam' ? 'ml' : language === 'english' ? 'en' : 'ar';

      const res = await fetch('/api/handwriting', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          language: apiLang,
          writingWidth: boxW,
          writingHeight: boxH,
          strokes: pendingStrokes.map((s) =>
            s.points.map((p) => ({
              x: p.x - offsetX,
              y: p.y - offsetY,
              t: p.t,
            }))
          ),
        }),
      });

      const data = (await res.json()) as { candidates?: string[] };
      const rawCandidates = Array.isArray(data?.candidates) ? data.candidates : [];
      const rawOffsetStrokes = pendingStrokes.map((s) =>
        s.points.map((p) => ({ x: p.x, y: p.y }))
      );

      if (rawCandidates.length === 0) {
        if (isRtl) {
          const soloMark = attachHandwrittenHarakat({
            recognizedText: '',
            strokes: rawOffsetStrokes,
            enableArabiMalayalamNuqta: language === 'arabiMalayalam',
          });
          if (isCombiningArabicString(soloMark)) {
            handleKeyDiacritic(soloMark);
            setPendingStrokes([]);
            return;
          }
        }
        setPendingStrokes([]);
        showToast('No matching text recognized');
        return;
      }

      let bestMatch = rawCandidates[0];
      if (isRtl) {
        const enhanced = attachHandwrittenHarakat({
          recognizedText: bestMatch,
          strokes: rawOffsetStrokes,
          enableArabiMalayalamNuqta: language === 'arabiMalayalam',
        });
        if (isCombiningArabicString(enhanced)) {
          handleKeyDiacritic(enhanced);
          setPendingStrokes([]);
          return;
        }
        bestMatch = enhanced;
      }

      const mergedCandidates = [
        bestMatch,
        ...rawCandidates.filter((c) => c !== bestMatch),
      ];
      setCandidates(mergedCandidates);

      const cursor = getCursorPos();
      const before = boardText.slice(0, cursor);
      const after = boardText.slice(cursor);
      const needsSpace = before.length > 0 && !/[\s\n]$/.test(before);
      const insertion = `${needsSpace ? ' ' : ''}${bestMatch}`;
      const nextText = `${before}${insertion}${after}`;
      const startIdx = before.length + (needsSpace ? 1 : 0);
      const endIdx = startIdx + bestMatch.length;
      setLastInsertRange({ start: startIdx, end: endIdx });
      commitEdit(nextText, endIdx);
      setPendingStrokes([]);
    } catch {
      showToast('No matching text recognized');
    } finally {
      setIsRecognizing(false);
    }
  };

  const handlePickCandidate = (candidate: string) => {
    if (!lastInsertRange) return;
    const { start, end } = lastInsertRange;
    if (start < 0 || end > boardText.length || start > end) return;
    const nextText = `${boardText.slice(0, start)}${candidate}${boardText.slice(end)}`;
    const nextEnd = start + candidate.length;
    setLastInsertRange({ start, end: nextEnd });
    commitEdit(nextText, nextEnd);
  };

  const presetWidthPx = kbSize === 'S' ? 350 : kbSize === 'L' ? 580 : 460;

  const startKbDrag = (
    e: React.PointerEvent<HTMLElement>,
    mode: 'move' | 'resize'
  ) => {
    e.stopPropagation();
    e.currentTarget.setPointerCapture(e.pointerId);
    const board = boardContainerRef.current;
    const kb = floatingKbRef.current;
    if (!board || !kb) return;
    const boardRect = board.getBoundingClientRect();
    const kbRect = kb.getBoundingClientRect();
    dragStateRef.current = {
      mode,
      startClientX: e.clientX,
      startClientY: e.clientY,
      origX: kbRect.left - boardRect.left,
      origY: kbRect.top - boardRect.top,
      origW: kbRect.width,
    };
  };

  const moveKbDrag = (e: React.PointerEvent<HTMLElement>) => {
    const st = dragStateRef.current;
    const board = boardContainerRef.current;
    const kb = floatingKbRef.current;
    if (!st || !board || !kb) return;
    const boardW = board.clientWidth;
    const boardH = board.clientHeight;
    const margin = 8;

    if (st.mode === 'move') {
      const kbW = kb.offsetWidth;
      const kbH = kb.offsetHeight;
      const maxX = Math.max(margin, boardW - kbW - margin);
      const maxY = Math.max(margin, boardH - kbH - margin);
      const nextX = Math.max(
        margin,
        Math.min(maxX, st.origX + (e.clientX - st.startClientX))
      );
      const nextY = Math.max(
        margin,
        Math.min(maxY, st.origY + (e.clientY - st.startClientY))
      );
      setKbPos({ x: nextX, y: nextY });
    } else {
      const minW = Math.min(316, boardW - margin * 2);
      const maxW = Math.max(minW, boardW - margin * 2);
      const nextW = Math.max(
        minW,
        Math.min(maxW, st.origW + (e.clientX - st.startClientX))
      );
      setKbWidthOverride(nextW);
    }
  };

  const endKbDrag = () => {
    dragStateRef.current = null;
  };

  const handleCopy = async () => {
    if (!boardText.trim()) return;
    try {
      await navigator.clipboard.writeText(boardText);
      setCopied(true);
      showToast(t.arabiMalayalamCopied);
      setTimeout(() => setCopied(false), 1800);
    } catch {
      // ignore
    }
  };

  const handleSavePng = async () => {
    if (!boardText.trim() && strokes.length === 0) return;
    if (typeof document !== 'undefined' && document.fonts?.ready) {
      await document.fonts.ready;
    }

    const out = document.createElement('canvas');
    out.width = 1080;
    out.height = 680;
    const ctx = out.getContext('2d');
    if (!ctx) return;

    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, out.width, out.height);

    // Subtle ruled lines
    ctx.strokeStyle = '#e5efe9';
    ctx.lineWidth = 1.5;
    for (let y = 84; y < out.height - 40; y += 64) {
      ctx.beginPath();
      ctx.moveTo(36, y);
      ctx.lineTo(out.width - 36, y);
      ctx.stroke();
    }

    if (boardText.trim()) {
      ctx.fillStyle = inkColor;
      const fontFamily =
        language === 'arabiMalayalam'
          ? '"Scheherazade New", "Noto Naskh Arabic", "Amiri", serif'
          : language === 'arabic'
          ? '"Amiri", "Noto Naskh Arabic", serif'
          : '"Noto Sans Malayalam", system-ui, sans-serif';
      ctx.font = `700 ${Math.round(fontSize * 1.4)}px ${fontFamily}`;
      ctx.direction = isRtl ? 'rtl' : 'ltr';
      ctx.textAlign = isRtl ? 'right' : 'left';
      const lines = boardText.split('\n');
      let y = 110;
      for (const line of lines) {
        ctx.fillText(line, isRtl ? out.width - 56 : 56, y);
        y += Math.round(fontSize * 2.1);
      }
    }

    if (canvasRef.current) {
      ctx.drawImage(canvasRef.current, 0, 0, out.width, out.height);
    }

    out.toBlob((blob) => {
      if (!blob) return;
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = 'ibadia_whiteboard.png';
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
      showToast(t.arabiMalayalamPngReady);
    }, 'image/png');
  };

  const fontClass =
    language === 'arabiMalayalam'
      ? 'font-arabi-malayalam'
      : language === 'arabic'
      ? 'font-arabic'
      : language === 'malayalam'
      ? 'font-malayalam'
      : 'font-sans';

  return (
    <div className="mx-auto max-w-4xl px-4 pb-28 space-y-3">
      {/* Toolbar: Language Mode, Ink Colors, Draw Toggle & Export */}
      <div className="flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-[var(--border-color)] bg-[var(--bg-card)] p-2.5 shadow-sm">
        <div className="flex flex-wrap items-center gap-1.5">
          {(
            [
              ['arabiMalayalam', 'عربي-مل'],
              ['arabic', 'العربية'],
              ['malayalam', 'മലയാളം'],
              ['english', 'English'],
            ] as Array<[BoardLang, string]>
          ).map(([id, label]) => (
            <button
              key={id}
              type="button"
              onClick={() => {
                setLanguage(id);
                if (id === 'arabiMalayalam') {
                  setShowKeyboard(true);
                  setKbMinimized(false);
                }
              }}
              className={`min-h-[38px] rounded-xl px-3 py-1.5 text-xs font-bold border transition cursor-pointer ${
                language === id
                  ? 'border-emerald-600 bg-emerald-600 text-white'
                  : 'border-[var(--border-color)] bg-[var(--bg-page)] text-[var(--text-primary)] hover:bg-[var(--bg-elevated)]'
              }`}
            >
              {label}
            </button>
          ))}
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <div className="flex items-center gap-1.5 px-1">
            {INK_COLORS.map((c) => (
              <button
                key={c}
                type="button"
                onClick={() => setInkColor(c)}
                style={{ backgroundColor: c }}
                className={`w-6 h-6 rounded-full border-2 transition cursor-pointer ${
                  inkColor === c
                    ? 'border-emerald-500 scale-110'
                    : 'border-white/70 dark:border-slate-700'
                }`}
                aria-label={`Select color ${c}`}
              />
            ))}
          </div>

          <div className="inline-flex items-center rounded-xl border border-[var(--border-color)] bg-[var(--bg-page)] px-1">
            <button
              type="button"
              onClick={() => setFontSize((s) => Math.max(20, s - 4))}
              className="w-8 h-8 flex items-center justify-center cursor-pointer"
              aria-label="Smaller"
            >
              <Minus className="w-3.5 h-3.5" />
            </button>
            <span className="px-1.5 text-xs font-bold tabular-nums">
              {fontSize}
            </span>
            <button
              type="button"
              onClick={() => setFontSize((s) => Math.min(56, s + 4))}
              className="w-8 h-8 flex items-center justify-center cursor-pointer"
              aria-label="Larger"
            >
              <Plus className="w-3.5 h-3.5" />
            </button>
          </div>

          <button
            type="button"
            onClick={() =>
              setToolMode((m) => (m === 'handwrite' ? 'type' : 'handwrite'))
            }
            className={`min-h-[38px] inline-flex items-center gap-1.5 rounded-xl border px-3 py-1.5 text-xs font-bold cursor-pointer ${
              toolMode === 'handwrite'
                ? 'border-emerald-600 bg-emerald-600 text-white'
                : 'border-[var(--border-color)] bg-[var(--bg-page)] text-[var(--text-primary)]'
            }`}
          >
            <PencilLine className="w-3.5 h-3.5" />
            <span>Handwrite</span>
          </button>

          <button
            type="button"
            onClick={() => setToolMode((m) => (m === 'draw' ? 'type' : 'draw'))}
            className={`min-h-[38px] inline-flex items-center gap-1.5 rounded-xl border px-3 py-1.5 text-xs font-bold cursor-pointer ${
              toolMode === 'draw'
                ? 'border-amber-500 bg-amber-500/15 text-amber-800 dark:text-amber-300'
                : 'border-[var(--border-color)] bg-[var(--bg-page)] text-[var(--text-primary)]'
            }`}
          >
            <PenTool className="w-3.5 h-3.5" />
            <span>{toolMode === 'draw' ? 'Draw ON' : 'Draw'}</span>
          </button>

          {pendingStrokes.length > 0 && (
            <button
              type="button"
              onClick={handleConvertHandwriting}
              disabled={isRecognizing}
              className="min-h-[38px] inline-flex items-center gap-1.5 rounded-xl bg-emerald-600 px-3 py-1.5 text-xs font-bold text-white shadow-sm cursor-pointer disabled:opacity-60"
            >
              {isRecognizing ? (
                <Loader2 className="w-3.5 h-3.5 animate-spin" />
              ) : (
                <Check className="w-3.5 h-3.5" />
              )}
              <span>Convert</span>
            </button>
          )}
        </div>
      </div>

      {/* Candidate Suggestions Strip After Handwriting Conversion */}
      {candidates.length > 0 && lastInsertRange && (
        <div className="flex flex-wrap items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] px-3 py-1.5">
          {candidates.map((cand) => (
            <button
              key={cand}
              type="button"
              onClick={() => handlePickCandidate(cand)}
              className={`min-h-[34px] rounded-lg border border-[var(--border-color)] bg-[var(--bg-page)] hover:bg-[var(--bg-elevated)] px-2.5 py-1 text-sm font-bold text-[var(--text-primary)] cursor-pointer ${
                isRtl
                  ? language === 'arabiMalayalam'
                    ? 'font-arabi-malayalam'
                    : 'font-arabic'
                  : 'font-sans'
              }`}
              dir={isRtl ? 'rtl' : 'ltr'}
            >
              {cand}
            </button>
          ))}
          <button
            type="button"
            onClick={() => setCandidates([])}
            className="ml-auto w-7 h-7 rounded-lg hover:bg-[var(--bg-elevated)] flex items-center justify-center text-[var(--text-muted)] cursor-pointer"
            aria-label="Close candidates"
          >
            <X className="w-3.5 h-3.5" />
          </button>
        </div>
      )}

      {/* Interactive Ruled Board + Drawing Canvas + Floating Arabi-Malayalam Keyboard */}
      <div
        ref={boardContainerRef}
        className="relative rounded-2xl border border-[var(--border-color)] bg-white dark:bg-[#111815] shadow-sm overflow-hidden min-h-[440px] sm:min-h-[500px]"
      >
        <textarea
          ref={textareaRef}
          dir={isRtl ? 'rtl' : 'ltr'}
          rows={8}
          value={boardText}
          onChange={(e) => setBoardText(e.target.value)}
          placeholder={
            language === 'arabiMalayalam'
              ? t.arabiMalayalamOutputHint
              : t.whiteboardTitle
          }
          style={{ fontSize: `${fontSize}px`, color: inkColor }}
          className={`w-full min-h-[440px] sm:min-h-[500px] bg-transparent px-5 py-4 ${fontClass} font-bold leading-[1.85] ${
            isRtl ? 'text-right' : 'text-left'
          } focus:outline-none resize-y`}
        />

        <canvas
          ref={canvasRef}
          width={1080}
          height={680}
          onPointerDown={handlePointerDown}
          onPointerMove={handlePointerMove}
          onPointerUp={handlePointerUp}
          onPointerCancel={handlePointerUp}
          className={`absolute inset-0 w-full h-full touch-none ${
            isCanvasActive ? 'pointer-events-auto cursor-crosshair' : 'pointer-events-none'
          }`}
        />

        {/* Floating Movable / Resizable / Minimizable Arabi-Malayalam Keyboard Overlay */}
        {language === 'arabiMalayalam' && showKeyboard && (
          <div
            ref={floatingKbRef}
            style={
              kbPos
                ? {
                    left: `${kbPos.x}px`,
                    top: `${kbPos.y}px`,
                    width: kbMinimized
                      ? '226px'
                      : `${kbWidthOverride ?? presetWidthPx}px`,
                    maxWidth: 'calc(100% - 16px)',
                  }
                : {
                    left: '50%',
                    bottom: '10px',
                    transform: 'translateX(-50%)',
                    width: kbMinimized
                      ? '226px'
                      : `${kbWidthOverride ?? presetWidthPx}px`,
                    maxWidth: 'calc(100% - 16px)',
                  }
            }
            className="absolute z-20 rounded-2xl border border-amber-500/45 bg-[var(--bg-elevated)]/95 backdrop-blur-md shadow-xl overflow-hidden max-h-[calc(100%-16px)] flex flex-col"
          >
            {/* Draggable Header Bar */}
            <div className="flex items-center justify-between gap-1.5 border-b border-[var(--border-color)] bg-emerald-600/10 px-2 py-1">
              <div
                onPointerDown={(e) => startKbDrag(e, 'move')}
                onPointerMove={moveKbDrag}
                onPointerUp={endKbDrag}
                onPointerCancel={endKbDrag}
                className="flex-1 min-w-0 flex items-center gap-1.5 cursor-grab active:cursor-grabbing select-none touch-none py-0.5"
                title="Drag to move keyboard"
              >
                <GripHorizontal className="w-4 h-4 text-[var(--text-muted)] shrink-0" />
                <span className="font-arabi-malayalam text-sm font-bold text-[var(--emerald-primary)] shrink-0">
                  عربي-مل
                </span>
                {!kbMinimized && (
                  <span className="text-[10px] font-bold text-[var(--text-muted)] truncate">
                    Drag
                  </span>
                )}
              </div>

              {!kbMinimized && (
                <>
                  <div className="flex items-center gap-0.5">
                    {(['S', 'M', 'L'] as const).map((sz) => (
                      <button
                        key={sz}
                        type="button"
                        onClick={() => {
                          setKbSize(sz);
                          setKbWidthOverride(null);
                        }}
                        className={`px-1.5 py-0.5 rounded text-[10px] font-extrabold cursor-pointer transition ${
                          kbSize === sz && kbWidthOverride === null
                            ? 'bg-[var(--emerald-primary)] text-white'
                            : 'bg-[var(--bg-card)] text-[var(--text-muted)] hover:text-[var(--text-primary)]'
                        }`}
                      >
                        {sz}
                      </button>
                    ))}
                  </div>

                  <button
                    type="button"
                    onClick={handleBackspace}
                    title="Backspace"
                    aria-label="Backspace"
                    className="w-7 h-7 rounded-lg border border-rose-500/30 bg-rose-500/10 hover:bg-rose-500/20 flex items-center justify-center text-rose-700 dark:text-rose-300 cursor-pointer"
                  >
                    <Delete className="w-3.5 h-3.5" />
                  </button>
                </>
              )}

              <button
                type="button"
                onClick={() => setKbMinimized((v) => !v)}
                title={kbMinimized ? 'Expand keyboard' : 'Minimize keyboard'}
                aria-label={kbMinimized ? 'Expand keyboard' : 'Minimize keyboard'}
                className="w-7 h-7 rounded-lg hover:bg-[var(--bg-card)] flex items-center justify-center text-[var(--text-primary)] cursor-pointer"
              >
                {kbMinimized ? (
                  <Maximize2 className="w-3.5 h-3.5" />
                ) : (
                  <Minimize2 className="w-3.5 h-3.5" />
                )}
              </button>

              <button
                type="button"
                onClick={() => {
                  setShowKeyboard(false);
                  setKbMinimized(false);
                }}
                title={t.arabiMalayalamHideKeyboard}
                aria-label={t.arabiMalayalamHideKeyboard}
                className="w-7 h-7 rounded-lg hover:bg-[var(--bg-card)] flex items-center justify-center text-[var(--text-muted)] cursor-pointer"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            </div>

            {!kbMinimized && (
              <div className="overflow-y-auto p-1.5 space-y-1">
                <ArabiMalayalamKeyboard
                  compact={kbSize !== 'L'}
                  hideHeader
                  onTapDiacritic={handleKeyDiacritic}
                  onTapText={handleKeyText}
                  onBackspace={handleBackspace}
                  onSpace={() => handleKeyText(' ')}
                  onEnter={() => handleKeyText('\n')}
                />
                <div className="flex justify-end">
                  <button
                    type="button"
                    onPointerDown={(e) => startKbDrag(e, 'resize')}
                    onPointerMove={moveKbDrag}
                    onPointerUp={endKbDrag}
                    onPointerCancel={endKbDrag}
                    className="inline-flex items-center gap-1 px-1.5 py-0.5 text-[9px] font-bold text-[var(--text-muted)] hover:text-[var(--text-primary)] cursor-ew-resize select-none touch-none"
                    title="Drag to resize width"
                  >
                    <span>Resize</span>
                    <Maximize2 className="w-2.5 h-2.5" />
                  </button>
                </div>
              </div>
            )}
          </div>
        )}
      </div>

      {/* Board Actions */}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          onClick={handleCopy}
          disabled={!boardText.trim()}
          className="min-h-[42px] inline-flex items-center gap-1.5 rounded-xl bg-[var(--emerald-primary)] px-3.5 py-2 text-xs font-bold text-white disabled:opacity-40 cursor-pointer"
        >
          {copied ? <Check className="w-4 h-4" /> : <Copy className="w-4 h-4" />}
          <span>{t.arabiMalayalamCopyBtn}</span>
        </button>

        <button
          type="button"
          onClick={handleSavePng}
          disabled={!boardText.trim() && strokes.length === 0}
          className="min-h-[42px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] px-3 py-2 text-xs font-bold text-[var(--text-primary)] disabled:opacity-40 cursor-pointer"
        >
          <Download className="w-4 h-4" />
          <span>{t.arabiMalayalamSavePng}</span>
        </button>

        <button
          type="button"
          onClick={() => {
            if (pendingStrokes.length > 0) {
              setPendingStrokes((prev) => prev.slice(0, -1));
            } else {
              setStrokes((prev) => prev.slice(0, -1));
            }
          }}
          disabled={strokes.length === 0 && pendingStrokes.length === 0}
          className="min-h-[42px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] px-3 py-2 text-xs font-bold text-[var(--text-primary)] disabled:opacity-40 cursor-pointer"
        >
          <Undo2 className="w-4 h-4" />
          <span>Undo Stroke</span>
        </button>

        <button
          type="button"
          onClick={() => {
            setStrokes([]);
            setPendingStrokes([]);
          }}
          disabled={strokes.length === 0 && pendingStrokes.length === 0}
          className="min-h-[42px] inline-flex items-center gap-1.5 rounded-xl border border-[var(--border-color)] bg-[var(--bg-card)] px-3 py-2 text-xs font-bold text-[var(--text-primary)] disabled:opacity-40 cursor-pointer"
        >
          <Eraser className="w-4 h-4" />
          <span>Clear Ink</span>
        </button>

        <button
          type="button"
          onClick={() => {
            setBoardText('');
            setStrokes([]);
            setPendingStrokes([]);
            setCandidates([]);
            setLastInsertRange(null);
          }}
          disabled={!boardText && strokes.length === 0 && pendingStrokes.length === 0}
          className="min-h-[42px] inline-flex items-center gap-1.5 rounded-xl border border-rose-500/30 bg-rose-500/10 px-3 py-2 text-xs font-bold text-rose-700 dark:text-rose-300 disabled:opacity-40 cursor-pointer"
        >
          <Trash2 className="w-4 h-4" />
          <span>{t.arabiMalayalamClearBtn}</span>
        </button>

        {language === 'arabiMalayalam' && (
          <button
            type="button"
            onClick={() => {
              setShowKeyboard((v) => !v);
              setKbMinimized(false);
            }}
            className={`min-h-[42px] inline-flex items-center gap-1.5 rounded-xl border px-3 py-2 text-xs font-bold cursor-pointer ${
              showKeyboard
                ? 'border-emerald-600/45 bg-emerald-500/12 text-[var(--emerald-primary)]'
                : 'border-[var(--border-color)] bg-[var(--bg-card)] text-[var(--text-primary)]'
            }`}
          >
            <Keyboard className="w-4 h-4" />
            <span>
              {showKeyboard
                ? t.arabiMalayalamHideKeyboard
                : t.arabiMalayalamShowKeyboard}
            </span>
          </button>
        )}
      </div>
    </div>
  );
}
