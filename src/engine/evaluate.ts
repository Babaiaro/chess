/**
 * Static evaluation: "how good is this position, without looking ahead?"
 *
 * Score is in centipawns (100 = one pawn). Every term is computed twice, for
 * the middlegame (mg) and the endgame (eg), then blended by game phase: with
 * all pieces on the board we use mg, with only kings and pawns we use eg.
 * This is called a "tapered" evaluation.
 */
import {
  BISHOP, BISHOP_OFFSETS, BLACK, KING, KNIGHT, KNIGHT_OFFSETS, PAWN, Position, ROOK,
  ROOK_OFFSETS, KING_OFFSETS, WHITE, colorOf, sq88, sqFile, sqRank, typeOf,
} from './position';

export const PIECE_VALUE = [0, 100, 320, 330, 500, 900, 0];
const PHASE_WEIGHT = [0, 0, 1, 1, 2, 4, 0];
const MAX_PHASE = 24;

// Piece-square tables, written as you see the board from White's side
// (first row = rank 8). Black uses the same tables mirrored.
// prettier-ignore
const PST_PAWN_MG = [
   0,  0,  0,  0,  0,  0,  0,  0,
  50, 50, 50, 50, 50, 50, 50, 50,
  10, 10, 20, 30, 30, 20, 10, 10,
   5,  5, 10, 25, 25, 10,  5,  5,
   0,  0,  0, 20, 20,  0,  0,  0,
   5, -5,-10,  0,  0,-10, -5,  5,
   5, 10, 10,-20,-20, 10, 10,  5,
   0,  0,  0,  0,  0,  0,  0,  0,
];
// prettier-ignore
const PST_PAWN_EG = [
   0,  0,  0,  0,  0,  0,  0,  0,
  80, 80, 80, 80, 80, 80, 80, 80,
  50, 50, 50, 50, 50, 50, 50, 50,
  30, 30, 30, 30, 30, 30, 30, 30,
  15, 15, 15, 15, 15, 15, 15, 15,
   5,  5,  5,  5,  5,  5,  5,  5,
   0,  0,  0,  0,  0,  0,  0,  0,
   0,  0,  0,  0,  0,  0,  0,  0,
];
// prettier-ignore
const PST_KNIGHT = [
  -50,-40,-30,-30,-30,-30,-40,-50,
  -40,-20,  0,  0,  0,  0,-20,-40,
  -30,  0, 10, 15, 15, 10,  0,-30,
  -30,  5, 15, 20, 20, 15,  5,-30,
  -30,  0, 15, 20, 20, 15,  0,-30,
  -30,  5, 10, 15, 15, 10,  5,-30,
  -40,-20,  0,  5,  5,  0,-20,-40,
  -50,-40,-30,-30,-30,-30,-40,-50,
];
// prettier-ignore
const PST_BISHOP = [
  -20,-10,-10,-10,-10,-10,-10,-20,
  -10,  0,  0,  0,  0,  0,  0,-10,
  -10,  0,  5, 10, 10,  5,  0,-10,
  -10,  5,  5, 10, 10,  5,  5,-10,
  -10,  0, 10, 10, 10, 10,  0,-10,
  -10, 10, 10, 10, 10, 10, 10,-10,
  -10,  5,  0,  0,  0,  0,  5,-10,
  -20,-10,-10,-10,-10,-10,-10,-20,
];
// prettier-ignore
const PST_ROOK = [
   0,  0,  0,  0,  0,  0,  0,  0,
   5, 10, 10, 10, 10, 10, 10,  5,
  -5,  0,  0,  0,  0,  0,  0, -5,
  -5,  0,  0,  0,  0,  0,  0, -5,
  -5,  0,  0,  0,  0,  0,  0, -5,
  -5,  0,  0,  0,  0,  0,  0, -5,
  -5,  0,  0,  0,  0,  0,  0, -5,
   0,  0,  0,  5,  5,  0,  0,  0,
];
// prettier-ignore
const PST_QUEEN = [
  -20,-10,-10, -5, -5,-10,-10,-20,
  -10,  0,  0,  0,  0,  0,  0,-10,
  -10,  0,  5,  5,  5,  5,  0,-10,
   -5,  0,  5,  5,  5,  5,  0, -5,
    0,  0,  5,  5,  5,  5,  0, -5,
  -10,  5,  5,  5,  5,  5,  0,-10,
  -10,  0,  5,  0,  0,  0,  0,-10,
  -20,-10,-10, -5, -5,-10,-10,-20,
];
// prettier-ignore
const PST_KING_MG = [
  -30,-40,-40,-50,-50,-40,-40,-30,
  -30,-40,-40,-50,-50,-40,-40,-30,
  -30,-40,-40,-50,-50,-40,-40,-30,
  -30,-40,-40,-50,-50,-40,-40,-30,
  -20,-30,-30,-40,-40,-30,-30,-20,
  -10,-20,-20,-20,-20,-20,-20,-10,
   20, 20,  0,  0,  0,  0, 20, 20,
   20, 30, 10,  0,  0, 10, 30, 20,
];
// prettier-ignore
const PST_KING_EG = [
  -50,-40,-30,-20,-20,-30,-40,-50,
  -30,-20,-10,  0,  0,-10,-20,-30,
  -30,-10, 20, 30, 30, 20,-10,-30,
  -30,-10, 30, 40, 40, 30,-10,-30,
  -30,-10, 30, 40, 40, 30,-10,-30,
  -30,-10, 20, 30, 30, 20,-10,-30,
  -30,-30,  0,  0,  0,  0,-30,-30,
  -50,-30,-30,-30,-30,-30,-30,-50,
];

const PST_MG = [[], PST_PAWN_MG, PST_KNIGHT, PST_BISHOP, PST_ROOK, PST_QUEEN, PST_KING_MG];
const PST_EG = [[], PST_PAWN_EG, PST_KNIGHT, PST_BISHOP, PST_ROOK, PST_QUEEN, PST_KING_EG];

const PASSED_BONUS = [0, 5, 10, 20, 35, 60, 100, 0]; // by rank from the pawn's own side
const MOBILITY_MG = [0, 0, 4, 5, 2, 1, 0];
const MOBILITY_EG = [0, 0, 4, 5, 4, 2, 0];

export const TERMS = [
  'Material',
  'Piece-square tables',
  'Pawn structure',
  'Mobility',
  'King safety',
  'Bishop pair',
  'Rooks on open files',
] as const;
export type Term = (typeof TERMS)[number];

export interface EvalBreakdown {
  /** Final score from White's point of view. */
  total: number;
  /** 0 = pure endgame, 24 = all pieces on the board. */
  phase: number;
  terms: { name: Term; white: number; black: number }[];
  /** Per-square piece-square contribution (White positive), indexed rank*8+file. */
  squares: number[];
}

const pstIndex = (color: number, sq: number) =>
  color === WHITE ? (7 - sqRank(sq)) * 8 + sqFile(sq) : sqRank(sq) * 8 + sqFile(sq);

function analyse(pos: Position, detailed: boolean): EvalBreakdown | number {
  const b = pos.board;
  // mg/eg accumulators: [term][color]
  const mg = TERMS.map(() => [0, 0]);
  const eg = TERMS.map(() => [0, 0]);
  const squares = detailed ? new Array(64).fill(0) : [];
  const sqMg = detailed ? new Array(64).fill(0) : [];
  const sqEg = detailed ? new Array(64).fill(0) : [];

  let phase = 0;
  const bishops = [0, 0];
  // pawn files: count and the most/least advanced rank per file
  const pawnCount = [new Array(8).fill(0), new Array(8).fill(0)];
  const pawnMinRank = [new Array(8).fill(8), new Array(8).fill(8)];
  const pawnMaxRank = [new Array(8).fill(-1), new Array(8).fill(-1)];

  for (let sq = 0; sq < 128; sq++) {
    if (sq & 0x88) {
      sq += 7;
      continue;
    }
    const pc = b[sq];
    if (!pc) continue;
    const c = colorOf(pc);
    const t = typeOf(pc);
    phase += PHASE_WEIGHT[t];
    if (t === PAWN) {
      const f = sqFile(sq);
      const r = sqRank(sq);
      pawnCount[c][f]++;
      pawnMinRank[c][f] = Math.min(pawnMinRank[c][f], r);
      pawnMaxRank[c][f] = Math.max(pawnMaxRank[c][f], r);
    }
  }

  for (let sq = 0; sq < 128; sq++) {
    if (sq & 0x88) {
      sq += 7;
      continue;
    }
    const pc = b[sq];
    if (!pc) continue;
    const c = colorOf(pc);
    const them = c ^ 1;
    const t = typeOf(pc);
    const f = sqFile(sq);
    const r = sqRank(sq);

    // Material
    mg[0][c] += PIECE_VALUE[t];
    eg[0][c] += PIECE_VALUE[t];

    // Piece-square
    const idx = pstIndex(c, sq);
    mg[1][c] += PST_MG[t][idx];
    eg[1][c] += PST_EG[t][idx];
    if (detailed) {
      const sign = c === WHITE ? 1 : -1;
      sqMg[r * 8 + f] = sign * PST_MG[t][idx];
      sqEg[r * 8 + f] = sign * PST_EG[t][idx];
    }

    if (t === PAWN) {
      // Isolated: no friendly pawns on neighbouring files
      const left = f > 0 ? pawnCount[c][f - 1] : 0;
      const right = f < 7 ? pawnCount[c][f + 1] : 0;
      if (!left && !right) {
        mg[2][c] -= 12;
        eg[2][c] -= 15;
      }
      // Passed: no enemy pawn in front on this or neighbouring files
      let passed = true;
      for (let df = -1; df <= 1 && passed; df++) {
        const ff = f + df;
        if (ff < 0 || ff > 7) continue;
        if (c === WHITE ? pawnMaxRank[them][ff] > r : pawnMinRank[them][ff] < r) passed = false;
      }
      if (passed) {
        const rel = c === WHITE ? r : 7 - r;
        mg[2][c] += PASSED_BONUS[rel] >> 1;
        eg[2][c] += PASSED_BONUS[rel];
      }
    } else if (t !== KING) {
      // Mobility: squares this piece can move to (not blocked by own pieces)
      let n = 0;
      const offs = t === KNIGHT ? KNIGHT_OFFSETS : t === BISHOP ? BISHOP_OFFSETS : t === ROOK ? ROOK_OFFSETS : KING_OFFSETS;
      const slides = t !== KNIGHT;
      for (const o of offs) {
        for (let to = sq + o; !(to & 0x88); to += o) {
          const tg = b[to];
          if (tg && colorOf(tg) === c) break;
          n++;
          if (tg || !slides) break;
        }
      }
      mg[3][c] += n * MOBILITY_MG[t];
      eg[3][c] += n * MOBILITY_EG[t];
      if (t === BISHOP) bishops[c]++;
      if (t === ROOK) {
        if (!pawnCount[c][f] && !pawnCount[them][f]) {
          mg[6][c] += 20;
          eg[6][c] += 10;
        } else if (!pawnCount[c][f]) {
          mg[6][c] += 10;
          eg[6][c] += 5;
        }
      }
    } else {
      // King safety (middlegame only): pawn shield and open files near the king
      const fwd = c === WHITE ? 1 : -1;
      for (let df = -1; df <= 1; df++) {
        const ff = f + df;
        if (ff < 0 || ff > 7) continue;
        for (let dr = 1; dr <= 2; dr++) {
          const rr = r + fwd * dr;
          if (rr < 0 || rr > 7) continue;
          if (b[sq88(ff, rr)] === ((c << 3) | PAWN)) {
            mg[4][c] += dr === 1 ? 12 : 6;
            break;
          }
        }
        if (!pawnCount[c][ff]) mg[4][c] -= 15;
      }
    }
  }

  // Doubled pawns
  for (const c of [WHITE, BLACK])
    for (let f = 0; f < 8; f++)
      if (pawnCount[c][f] > 1) {
        mg[2][c] -= 12 * (pawnCount[c][f] - 1);
        eg[2][c] -= 20 * (pawnCount[c][f] - 1);
      }

  // Bishop pair
  for (const c of [WHITE, BLACK])
    if (bishops[c] >= 2) {
      mg[5][c] += 30;
      eg[5][c] += 50;
    }

  phase = Math.min(phase, MAX_PHASE);
  const taper = (m: number, e: number) => Math.round((m * phase + e * (MAX_PHASE - phase)) / MAX_PHASE);

  let total = 0;
  const terms = TERMS.map((name, i) => {
    const white = taper(mg[i][WHITE], eg[i][WHITE]);
    const black = taper(mg[i][BLACK], eg[i][BLACK]);
    total += white - black;
    return { name, white, black };
  });

  if (!detailed) return pos.side === WHITE ? total : -total;
  for (let i = 0; i < 64; i++) squares[i] = taper(sqMg[i], sqEg[i]);
  return { total, phase, terms, squares };
}

/** Score from the side-to-move's point of view (what the search needs). */
export function evaluate(pos: Position): number {
  return analyse(pos, false) as number;
}

/** Full breakdown from White's point of view (what the UI shows). */
export function evaluateDetailed(pos: Position): EvalBreakdown {
  return analyse(pos, true) as EvalBreakdown;
}

