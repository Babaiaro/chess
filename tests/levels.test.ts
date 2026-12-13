import { describe, expect, it } from 'vitest';
import { LEVELS, levelById, pickMove } from '../src/ui/levels';
import type { WireLine } from '../src/engine/worker';

const line = (mv: string, score: number, mate: number | null = null): WireLine => ({ score, mate, pv: [mv], san: [mv] });

describe('difficulty levels', () => {
  it('top levels always play the best move', () => {
    const lines = [line('e2e4', 50), line('d2d4', 40)];
    for (const l of LEVELS.filter((x) => x.mistakeRate === 0)) expect(pickMove(lines, l, 'e2e4', () => 0)).toBe('e2e4');
  });

  it('weak levels sometimes pick a worse move within the window', () => {
    const beginner = levelById(1);
    const lines = [line('e2e4', 50), line('d2d4', 0), line('g1f3', -1000)];
    expect(pickMove(lines, beginner, 'e2e4', () => 0)).toBe('d2d4'); // g1f3 is outside the window
  });

  it('never walks into a forced mate the best move avoids', () => {
    const lines = [line('e2e4', 0), line('f2f3', -99999, -1)];
    expect(pickMove(lines, levelById(1), 'e2e4', () => 0)).toBe('e2e4');
  });

  it('falls back to a valid level for unknown ids', () => {
    expect(levelById(99).id).toBeGreaterThan(0);
  });
});
