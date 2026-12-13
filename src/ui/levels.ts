import type { WireLine } from '../engine/worker';

// Difficulty levels for "Play vs engine". Weaker levels look less far ahead AND sometimes pick
// a worse move on purpose: with probability `mistakeRate` they choose at random among the
// candidate moves that score within `window` centipawns of the best one.

export interface Level {
  id: number;
  name: string;
  about: string;
  maxDepth: number;
  timeMs: number;
  /** How many candidate moves the engine considers (multi-PV), so it has worse ones to choose from. */
  candidates: number;
  mistakeRate: number;
  /** Largest loss (centipawns) a deliberate mistake may cost. */
  window: number;
}

export const LEVELS: Level[] = [
  { id: 1, name: 'Beginner', about: 'Looks one move ahead and often blunders pieces.', maxDepth: 1, timeMs: 300, candidates: 5, mistakeRate: 0.6, window: 400 },
  { id: 2, name: 'Easy', about: 'Sees simple threats, still makes clear mistakes.', maxDepth: 2, timeMs: 500, candidates: 4, mistakeRate: 0.4, window: 200 },
  { id: 3, name: 'Medium', about: 'Plays decent chess with the occasional slip.', maxDepth: 3, timeMs: 1000, candidates: 3, mistakeRate: 0.2, window: 100 },
  { id: 4, name: 'Hard', about: 'Always plays its best move, looking 6 moves deep.', maxDepth: 6, timeMs: 2000, candidates: 1, mistakeRate: 0, window: 0 },
  { id: 5, name: 'Master', about: 'Full strength: thinks up to 5 seconds a move.', maxDepth: 20, timeMs: 5000, candidates: 1, mistakeRate: 0, window: 0 },
];

export const DEFAULT_LEVEL = 2;

export const levelById = (id: number): Level => LEVELS.find((l) => l.id === id) ?? LEVELS[DEFAULT_LEVEL - 1];

/**
 * Chooses the move to play from the engine's candidate lines (best first, scores from the
 * mover's view). Never picks a move that walks into a forced mate the best move avoids.
 */
export function pickMove(lines: WireLine[], level: Level, best: string | null, rand: () => number = Math.random): string | null {
  const usable = lines.filter((l) => l.pv.length > 0);
  if (!usable.length || level.mistakeRate <= 0 || rand() >= level.mistakeRate) return best;
  const top = usable[0];
  const ok = usable.slice(1).filter((l) => {
    if (l.mate !== null && l.mate < 0 && !(top.mate !== null && top.mate < 0)) return false;
    return top.score - l.score <= level.window;
  });
  if (!ok.length) return best;
  return ok[Math.floor(rand() * ok.length)].pv[0];
}
