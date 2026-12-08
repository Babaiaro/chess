import { WHITE } from '../engine/position';

/** Format a score (side-to-move view) from White's point of view, e.g. "+0.35" or "M3". */
export function formatScore(score: number, mate: number | null, side: number): string {
  const sign = side === WHITE ? 1 : -1;
  if (mate !== null) {
    const m = mate * sign;
    return m > 0 ? `M${m}` : `-M${-m}`;
  }
  const v = (score * sign) / 100;
  return (v > 0 ? '+' : '') + v.toFixed(2);
}

/** White-view score in pawns, clamped for the eval bar. Mates map to ±10. */
export function whiteScore(score: number, mate: number | null, side: number): number {
  const sign = side === WHITE ? 1 : -1;
  if (mate !== null) return mate * sign > 0 ? 10 : -10;
  return Math.max(-10, Math.min(10, (score * sign) / 100));
}

/** "12. Nf3 Nc6 13. Bb5" style numbering for a line starting at (fullmove, side). */
export function numberLine(san: string[], fullmove: number, side: number): string {
  let out = '';
  let n = fullmove;
  let s = side;
  san.forEach((m, i) => {
    if (s === WHITE) out += `${n}. `;
    else if (i === 0) out += `${n}… `;
    out += m + ' ';
    if (s !== WHITE) n++;
    s ^= 1;
  });
  return out.trim();
}

export const fmtInt = (n: number) => n.toLocaleString('en-US');
export const fmtPct = (a: number, b: number) => (b ? `${Math.round((a / b) * 100)}%` : '—');
