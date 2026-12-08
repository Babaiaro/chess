/**
 * Search: "which move is best, looking ahead?"
 *
 *  - Negamax alpha-beta: explores the move tree, skipping branches that can't
 *    change the result.
 *  - Iterative deepening: search depth 1, then 2, then 3... Each finished
 *    depth gives a usable answer and improves move ordering for the next.
 *  - Principal variation search (PVS): after the first move, try to prove the
 *    others are worse with a cheap "null window" search; re-search only if one
 *    surprises us.
 *  - Transposition table (TT): remembers positions already searched (keyed by
 *    Zobrist hash), since the same position is reached by different move orders.
 *  - Move ordering: TT move, then captures (most valuable victim / least
 *    valuable attacker), then killer moves, then history heuristic.
 *  - Null-move pruning: "if I pass and I'm still winning, this node is too good
 *    for the opponent to allow" — prune it.
 *  - Late move reductions (LMR): quiet moves sorted late are searched one ply
 *    shallower first.
 *  - Quiescence search: at the horizon, keep searching captures so we never
 *    evaluate in the middle of an exchange.
 */
import { evaluate, PIECE_VALUE } from './evaluate';
import {
  FLAG_EP, PAWN, Position, moveFrom, movePromo, moveTo, moveFlags, moveToUci, typeOf,
} from './position';

export const MATE = 100000;
export const INF = 1000000;
const MAX_PLY = 128;
const TT_BITS = 20;
const TT_SIZE = 1 << TT_BITS;
const TT_MASK = TT_SIZE - 1;
const TT_EXACT = 1;
const TT_LOWER = 2; // score is at least this (beta cutoff)
const TT_UPPER = 3; // score is at most this (no move beat alpha)

export interface SearchStats {
  nodes: number;
  qnodes: number;
  ttProbes: number;
  ttHits: number;
  ttCutoffs: number;
  betaCutoffs: number;
  firstMoveCutoffs: number;
  nullCutoffs: number;
  lmrReductions: number;
  lmrResearches: number;
  pvsResearches: number;
}

export interface SearchLine {
  /** Centipawns from the side-to-move's view. */
  score: number;
  /** Moves to mate (positive = side to move mates), or null. */
  mate: number | null;
  pv: number[];
}

export interface SearchInfo {
  depth: number;
  seldepth: number;
  timeMs: number;
  nps: number;
  lines: SearchLine[];
  stats: SearchStats;
}

export interface SearchOptions {
  maxDepth: number;
  timeMs: number;
  multiPV: number;
  onInfo?: (info: SearchInfo) => void;
}

export interface SearchResult {
  bestMove: number;
  info: SearchInfo | null;
}

const emptyStats = (): SearchStats => ({
  nodes: 0, qnodes: 0, ttProbes: 0, ttHits: 0, ttCutoffs: 0, betaCutoffs: 0,
  firstMoveCutoffs: 0, nullCutoffs: 0, lmrReductions: 0, lmrResearches: 0, pvsResearches: 0,
});

export const mateIn = (score: number): number | null => {
  if (score > MATE - MAX_PLY) return Math.ceil((MATE - score) / 2);
  if (score < -MATE + MAX_PLY) return -Math.ceil((MATE + score) / 2);
  return null;
};

export class Searcher {
  // Transposition table, struct-of-arrays
  private ttKey = new Int32Array(TT_SIZE);
  private ttMove = new Int32Array(TT_SIZE);
  private ttScore = new Int32Array(TT_SIZE);
  private ttDepth = new Int8Array(TT_SIZE);
  private ttFlag = new Int8Array(TT_SIZE);

  private killers = new Int32Array(MAX_PLY * 2);
  private history = new Int32Array(16 * 128);
  private pvTable = new Int32Array(MAX_PLY * MAX_PLY);
  private pvLen = new Int32Array(MAX_PLY);

  private stats = emptyStats();
  private seldepth = 0;
  private deadline = 0;
  private stopped = false;
  private excluded: number[] = [];

  clear() {
    this.ttFlag.fill(0);
    this.history.fill(0);
    this.killers.fill(0);
  }

  search(pos: Position, opts: SearchOptions): SearchResult {
    const start = performance.now();
    this.deadline = start + opts.timeMs;
    this.stopped = false;
    this.stats = emptyStats();
    this.killers.fill(0);
    for (let i = 0; i < this.history.length; i++) this.history[i] >>= 2; // age history

    const rootMoves = pos.legalMoves();
    if (rootMoves.length === 0) return { bestMove: 0, info: null };
    const multiPV = Math.max(1, Math.min(opts.multiPV, rootMoves.length));

    let best: SearchResult = { bestMove: rootMoves[0], info: null };

    for (let depth = 1; depth <= opts.maxDepth; depth++) {
      this.seldepth = 0;
      const lines: SearchLine[] = [];
      this.excluded = [];
      for (let k = 0; k < multiPV; k++) {
        const score = this.negamax(pos, depth, -INF, INF, 0, true);
        if (this.stopped) break;
        const pv = Array.from(this.pvTable.subarray(0, this.pvLen[0]));
        if (!pv.length) break;
        lines.push({ score, mate: mateIn(score), pv });
        this.excluded.push(pv[0]);
      }
      this.excluded = [];
      if (!lines.length) break; // aborted before finishing even the main line
      if (this.stopped && lines.length < multiPV) {
        // Partial depth: the main line is still trustworthy, keep it.
        best = { bestMove: lines[0].pv[0], info: best.info };
        break;
      }
      lines.sort((a, b) => b.score - a.score);
      const timeMs = performance.now() - start;
      const info: SearchInfo = {
        depth,
        seldepth: this.seldepth,
        timeMs,
        nps: Math.round((this.stats.nodes / Math.max(timeMs, 1)) * 1000),
        lines,
        stats: { ...this.stats },
      };
      best = { bestMove: lines[0].pv[0], info };
      opts.onInfo?.(info);

      const m = lines[0].mate;
      if (m !== null && depth >= Math.abs(m) * 2 + 1) break; // forced mate found and confirmed
      if (rootMoves.length === 1 && depth >= 4) break; // only one legal move
      if (performance.now() - start > opts.timeMs * 0.55) break; // next depth won't finish
    }
    return best;
  }

  private checkTime() {
    if ((this.stats.nodes & 1023) === 0 && performance.now() > this.deadline) this.stopped = true;
  }

  private scoreMoves(pos: Position, moves: number[], ttMove: number, ply: number): number[] {
    const b = pos.board;
    return moves.map((m) => {
      if (m === ttMove) return 2_000_000;
      const victim = moveFlags(m) & FLAG_EP ? PAWN : typeOf(b[moveTo(m)]);
      const promo = movePromo(m);
      if (victim || promo) {
        // MVV-LVA: take the biggest piece with the smallest attacker first
        return 1_000_000 + PIECE_VALUE[victim] * 10 + PIECE_VALUE[promo] - typeOf(b[moveFrom(m)]);
      }
      if (m === this.killers[ply * 2]) return 900_000;
      if (m === this.killers[ply * 2 + 1]) return 800_000;
      return this.history[b[moveFrom(m)] * 128 + moveTo(m)];
    });
  }

  /** Selection sort step: bring the best-scored remaining move to index i. */
  private pick(moves: number[], scores: number[], i: number) {
    let bi = i;
    for (let j = i + 1; j < moves.length; j++) if (scores[j] > scores[bi]) bi = j;
    if (bi !== i) {
      [moves[i], moves[bi]] = [moves[bi], moves[i]];
      [scores[i], scores[bi]] = [scores[bi], scores[i]];
    }
  }

  private negamax(pos: Position, depth: number, alpha: number, beta: number, ply: number, allowNull: boolean): number {
    this.pvLen[ply] = 0;
    this.checkTime();
    if (this.stopped) return 0;

    if (ply > 0) {
      if (pos.halfmove >= 100 || pos.isRepetition() || pos.insufficientMaterial()) return 0;
      if (ply >= MAX_PLY - 1) return evaluate(pos);
    }

    const inCheck = pos.inCheck();
    if (inCheck) depth++; // check extension: never stop searching while in check
    if (depth <= 0) return this.quiesce(pos, alpha, beta, ply);

    this.stats.nodes++;
    const isPv = beta - alpha > 1;

    // ---- Transposition table probe
    const idx = pos.hashLo & TT_MASK;
    let ttMove = 0;
    this.stats.ttProbes++;
    if (this.ttFlag[idx] && this.ttKey[idx] === pos.hashHi) {
      this.stats.ttHits++;
      ttMove = this.ttMove[idx];
      if (ply > 0 && !isPv && this.ttDepth[idx] >= depth) {
        let s = this.ttScore[idx];
        if (s > MATE - MAX_PLY) s -= ply;
        else if (s < -MATE + MAX_PLY) s += ply;
        const f = this.ttFlag[idx];
        if (f === TT_EXACT || (f === TT_LOWER && s >= beta) || (f === TT_UPPER && s <= alpha)) {
          this.stats.ttCutoffs++;
          return s;
        }
      }
    }

    // ---- Null-move pruning
    if (allowNull && !isPv && !inCheck && ply > 0 && depth >= 3 && pos.hasNonPawnMaterial(pos.side) && evaluate(pos) >= beta) {
      const R = depth > 6 ? 3 : 2;
      pos.makeNull();
      const s = -this.negamax(pos, depth - 1 - R, -beta, -beta + 1, ply + 1, false);
      pos.unmakeNull();
      if (this.stopped) return 0;
      if (s >= beta) {
        this.stats.nullCutoffs++;
        return beta;
      }
    }

    const moves = pos.generate();
    const scores = this.scoreMoves(pos, moves, ttMove, ply);
    const alphaOrig = alpha;
    let bestScore = -INF;
    let bestMove = 0;
    let legal = 0;

    for (let i = 0; i < moves.length; i++) {
      this.pick(moves, scores, i);
      const m = moves[i];
      if (ply === 0 && this.excluded.includes(m)) continue;
      const quiet = !pos.board[moveTo(m)] && !movePromo(m) && !(moveFlags(m) & FLAG_EP);
      if (!pos.makeMove(m)) continue;
      legal++;

      let score: number;
      if (legal === 1) {
        score = -this.negamax(pos, depth - 1, -beta, -alpha, ply + 1, true);
      } else {
        // Late move reduction for quiet moves ordered late
        let reduction = 0;
        if (quiet && !inCheck && depth >= 3 && legal > 4 && scores[i] < 800_000) {
          reduction = legal > 10 ? 2 : 1;
          this.stats.lmrReductions++;
        }
        score = -this.negamax(pos, depth - 1 - reduction, -alpha - 1, -alpha, ply + 1, true);
        if (reduction && score > alpha && !this.stopped) {
          this.stats.lmrResearches++;
          score = -this.negamax(pos, depth - 1, -alpha - 1, -alpha, ply + 1, true);
        }
        if (score > alpha && score < beta && !this.stopped) {
          this.stats.pvsResearches++;
          score = -this.negamax(pos, depth - 1, -beta, -alpha, ply + 1, true);
        }
      }
      pos.unmakeMove();
      if (this.stopped) return 0;

      if (score > bestScore) {
        bestScore = score;
        bestMove = m;
        if (score > alpha) {
          alpha = score;
          // Update the principal variation: this move + the child's PV
          const base = ply * MAX_PLY;
          const child = (ply + 1) * MAX_PLY;
          this.pvTable[base] = m;
          const n = this.pvLen[ply + 1];
          for (let j = 0; j < n; j++) this.pvTable[base + 1 + j] = this.pvTable[child + j];
          this.pvLen[ply] = n + 1;

          if (score >= beta) {
            this.stats.betaCutoffs++;
            if (legal === 1) this.stats.firstMoveCutoffs++;
            if (quiet) {
              if (this.killers[ply * 2] !== m) {
                this.killers[ply * 2 + 1] = this.killers[ply * 2];
                this.killers[ply * 2] = m;
              }
              this.history[pos.board[moveFrom(m)] * 128 + moveTo(m)] += depth * depth;
            }
            break;
          }
        }
      }
    }

    if (legal === 0) {
      if (ply === 0 && this.excluded.length) return -INF; // all moves excluded (multi-PV)
      return inCheck ? -MATE + ply : 0; // checkmate or stalemate
    }

    if (!(ply === 0 && this.excluded.length)) {
      let s = bestScore;
      if (s > MATE - MAX_PLY) s += ply;
      else if (s < -MATE + MAX_PLY) s -= ply;
      this.ttKey[idx] = pos.hashHi;
      this.ttMove[idx] = bestMove;
      this.ttScore[idx] = s;
      this.ttDepth[idx] = depth;
      this.ttFlag[idx] = bestScore >= beta ? TT_LOWER : bestScore > alphaOrig ? TT_EXACT : TT_UPPER;
    }
    return bestScore;
  }

  private quiesce(pos: Position, alpha: number, beta: number, ply: number): number {
    this.pvLen[ply] = 0;
    this.stats.nodes++;
    this.stats.qnodes++;
    if (ply > this.seldepth) this.seldepth = ply;
    this.checkTime();
    if (this.stopped) return 0;

    const standPat = evaluate(pos);
    if (ply >= MAX_PLY - 1) return standPat;
    if (standPat >= beta) return standPat;
    if (standPat > alpha) alpha = standPat;

    const moves = pos.generate(true);
    const scores = this.scoreMoves(pos, moves, 0, ply);
    let best = standPat;
    for (let i = 0; i < moves.length; i++) {
      this.pick(moves, scores, i);
      const m = moves[i];
      // Delta pruning: even winning this piece can't lift us to alpha
      const victim = moveFlags(m) & FLAG_EP ? PAWN : typeOf(pos.board[moveTo(m)]);
      if (!movePromo(m) && standPat + PIECE_VALUE[victim] + 200 < alpha) continue;
      if (!pos.makeMove(m)) continue;
      const score = -this.quiesce(pos, -beta, -alpha, ply + 1);
      pos.unmakeMove();
      if (this.stopped) return 0;
      if (score > best) {
        best = score;
        if (score > alpha) {
          alpha = score;
          const base = ply * MAX_PLY;
          const child = (ply + 1) * MAX_PLY;
          this.pvTable[base] = m;
          const n = this.pvLen[ply + 1];
          for (let j = 0; j < n; j++) this.pvTable[base + 1 + j] = this.pvTable[child + j];
          this.pvLen[ply] = n + 1;
          if (score >= beta) break;
        }
      }
    }
    return best;
  }
}

/** Convert a PV of encoded moves to SAN, playing them on a copy of the position. */
export function pvToSan(pos: Position, pv: number[]): string[] {
  const p = pos.clone();
  const out: string[] = [];
  for (const m of pv) {
    const legal = p.legalMoves();
    if (!legal.includes(m)) break;
    out.push(p.toSan(m, legal));
    p.makeMove(m);
  }
  return out;
}

export { moveToUci };
