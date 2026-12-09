import { Position, WHITE } from '../engine/position';

export type Result = '1-0' | '0-1' | '1/2-1/2';

export interface GameRow {
  id: string;
  kind: 'online' | 'engine';
  created_by: string;
  white_id: string | null;
  black_id: string | null;
  start_fen: string;
  moves: string[];
  status: 'waiting' | 'active' | 'finished';
  result: Result | null;
  reason: string | null;
  draw_offer: string | null;
  version: number;
  created_at: string;
  updated_at: string;
}

export interface Outcome {
  result: Result;
  reason: string;
}

/** How the game ended, if the position on the board ends it. */
export function outcome(pos: Position): Outcome | null {
  if (pos.legalMoves().length === 0) {
    return pos.inCheck() ? { result: pos.side === WHITE ? '0-1' : '1-0', reason: 'checkmate' } : { result: '1/2-1/2', reason: 'stalemate' };
  }
  if (pos.halfmove >= 100) return { result: '1/2-1/2', reason: '50-move rule' };
  if (pos.repetitionCount() >= 3) return { result: '1/2-1/2', reason: 'threefold repetition' };
  if (pos.insufficientMaterial()) return { result: '1/2-1/2', reason: 'insufficient material' };
  return null;
}

export function describeOutcome(result: Result, reason: string | null): string {
  const winner = result === '1-0' ? 'White' : 'Black';
  const loser = result === '1-0' ? 'Black' : 'White';
  switch (reason) {
    case 'checkmate':
      return `Checkmate: ${winner} wins`;
    case 'stalemate':
      return 'Stalemate: draw';
    case '50-move rule':
      return 'Draw by the 50-move rule';
    case 'threefold repetition':
      return 'Draw by threefold repetition';
    case 'insufficient material':
      return 'Draw: insufficient material';
    case 'resignation':
      return `${loser} resigned: ${winner} wins`;
    case 'agreement':
      return 'Draw by agreement';
    default:
      return result === '1/2-1/2' ? 'Draw' : `${winner} wins`;
  }
}

/** Plays a move list from a FEN. Stops at the first move that is not legal (bad = true). */
export function replay(startFen: string, moves: string[]): { pos: Position; played: number; bad: boolean } {
  const pos = Position.fromFen(startFen);
  for (let i = 0; i < moves.length; i++) {
    const m = pos.parseUci(moves[i]);
    if (!m) return { pos, played: i, bad: true };
    pos.makeMove(m);
  }
  return { pos, played: moves.length, bad: false };
}

export function sanList(startFen: string, moves: string[]): string[] {
  const p = Position.fromFen(startFen);
  const out: string[] = [];
  for (const u of moves) {
    const m = p.parseUci(u);
    if (!m) break;
    out.push(p.toSan(m));
    p.makeMove(m);
  }
  return out;
}

const UUID = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i;
/** Pulls a game id out of a pasted invite link or a bare id. */
export const parseGameId = (text: string) => text.match(UUID)?.[0].toLowerCase() ?? null;

export const gameLink = (id: string) => `${window.location.origin}${window.location.pathname}?game=${id}`;
