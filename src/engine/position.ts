/**
 * Board representation: 0x88.
 *
 * The board is a 128-slot array. Square index = rank * 16 + file. The right
 * half of every row (files 8..15) is unused, so `sq & 0x88` is non-zero for
 * any square that is off the board. That makes "did this ray fall off the
 * edge?" a single bitwise test, which keeps move generation simple.
 */

export const WHITE = 0;
export const BLACK = 1;

export const PAWN = 1;
export const KNIGHT = 2;
export const BISHOP = 3;
export const ROOK = 4;
export const QUEEN = 5;
export const KING = 6;

/** A piece is (color << 3) | type. 0 means empty. */
export const makePiece = (color: number, type: number) => (color << 3) | type;
export const typeOf = (p: number) => p & 7;
export const colorOf = (p: number) => p >> 3;

// Castling right bits
export const WK = 1;
export const WQ = 2;
export const BK = 4;
export const BQ = 8;

// Move flags
export const FLAG_EP = 1;
export const FLAG_CASTLE = 2;
export const FLAG_DOUBLE = 4;

/**
 * A move is packed into one integer:
 *   bits 0-6   from square
 *   bits 7-13  to square
 *   bits 14-16 promotion piece type (0 = none)
 *   bits 17-19 flags
 */
export const encodeMove = (from: number, to: number, promo = 0, flags = 0) =>
  from | (to << 7) | (promo << 14) | (flags << 17);
export const moveFrom = (m: number) => m & 127;
export const moveTo = (m: number) => (m >> 7) & 127;
export const movePromo = (m: number) => (m >> 14) & 7;
export const moveFlags = (m: number) => (m >> 17) & 7;

export const sqFile = (sq: number) => sq & 7;
export const sqRank = (sq: number) => sq >> 4;
export const sq88 = (file: number, rank: number) => rank * 16 + file;
export const sqName = (sq: number) => 'abcdefgh'[sqFile(sq)] + (sqRank(sq) + 1);
export const parseSq = (s: string) => {
  const f = s.charCodeAt(0) - 97;
  const r = s.charCodeAt(1) - 49;
  if (f < 0 || f > 7 || r < 0 || r > 7) return -1;
  return sq88(f, r);
};

export const moveToUci = (m: number) =>
  sqName(moveFrom(m)) + sqName(moveTo(m)) + (movePromo(m) ? ' pnbrqk'[movePromo(m)] : '');

export const KNIGHT_OFFSETS = [33, 31, 18, 14, -33, -31, -18, -14];
export const KING_OFFSETS = [1, -1, 16, -16, 15, 17, -15, -17];
export const BISHOP_OFFSETS = [15, 17, -15, -17];
export const ROOK_OFFSETS = [1, -1, 16, -16];

export const START_FEN = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

// Castling rights survive a move only if neither the from- nor to-square
// touches a king or rook home square.
const CASTLE_MASK = new Int8Array(128).fill(15);
CASTLE_MASK[0] = 15 & ~WQ;
CASTLE_MASK[4] = 15 & ~(WK | WQ);
CASTLE_MASK[7] = 15 & ~WK;
CASTLE_MASK[112] = 15 & ~BQ;
CASTLE_MASK[116] = 15 & ~(BK | BQ);
CASTLE_MASK[119] = 15 & ~BK;

// ---------------------------------------------------------------------------
// Zobrist hashing: every (piece, square), side, castling state and en-passant
// file gets a random 64-bit key (stored as two 32-bit halves). The position
// hash is the XOR of the keys that apply, and is updated incrementally.
// ---------------------------------------------------------------------------
function mulberry32(seed: number) {
  return () => {
    seed |= 0;
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return (t ^ (t >>> 14)) | 0;
  };
}
const rnd = mulberry32(0xc0ffee);
const Z_PIECE_LO = new Int32Array(16 * 128).map(() => rnd());
const Z_PIECE_HI = new Int32Array(16 * 128).map(() => rnd());
const Z_CASTLE_LO = new Int32Array(16).map(() => rnd());
const Z_CASTLE_HI = new Int32Array(16).map(() => rnd());
const Z_EP_LO = new Int32Array(8).map(() => rnd());
const Z_EP_HI = new Int32Array(8).map(() => rnd());
const Z_SIDE_LO = rnd();
const Z_SIDE_HI = rnd();

const STACK = 4096;

export class Position {
  board = new Int8Array(128);
  side = WHITE;
  castling = 0;
  ep = -1;
  halfmove = 0;
  fullmove = 1;
  kings = [0, 0];
  hashLo = 0;
  hashHi = 0;

  // Undo stack (typed arrays avoid allocating an object per move)
  private sp = 0;
  private uMove = new Int32Array(STACK);
  private uCaptured = new Int8Array(STACK);
  private uCastling = new Int8Array(STACK);
  private uEp = new Int16Array(STACK);
  private uHalf = new Int16Array(STACK);
  private uHashLo = new Int32Array(STACK);
  private uHashHi = new Int32Array(STACK);

  /** Hashes of every position reached so far, for repetition detection. */
  histLo: number[] = [];
  histHi: number[] = [];

  static fromFen(fen: string): Position {
    const p = new Position();
    const parts = fen.trim().split(/\s+/);
    if (parts.length < 4) throw new Error('FEN needs at least 4 fields');
    const [placement, side, castle, ep, hm, fm] = parts;
    let rank = 7;
    let file = 0;
    const kingCount = [0, 0];
    for (const ch of placement) {
      if (ch === '/') {
        if (file !== 8) throw new Error(`Rank ${rank + 1} does not have 8 squares`);
        rank--;
        file = 0;
      } else if (ch >= '1' && ch <= '8') {
        file += Number(ch);
      } else {
        const type = 'pnbrqk'.indexOf(ch.toLowerCase()) + 1;
        if (type === 0 || file > 7 || rank < 0) throw new Error(`Bad character "${ch}" in FEN`);
        const color = ch === ch.toUpperCase() ? WHITE : BLACK;
        const sq = sq88(file, rank);
        p.board[sq] = makePiece(color, type);
        if (type === KING) {
          p.kings[color] = sq;
          kingCount[color]++;
        }
        file++;
      }
    }
    if (rank !== 0 || file !== 8) throw new Error('FEN board must have 8 ranks of 8 squares');
    if (kingCount[0] !== 1 || kingCount[1] !== 1) throw new Error('Each side needs exactly one king');
    if (side !== 'w' && side !== 'b') throw new Error('Side to move must be "w" or "b"');
    p.side = side === 'b' ? BLACK : WHITE;
    for (const c of castle) {
      if (c === 'K') p.castling |= WK;
      else if (c === 'Q') p.castling |= WQ;
      else if (c === 'k') p.castling |= BK;
      else if (c === 'q') p.castling |= BQ;
    }
    // Drop castling rights the board can't support
    const b = p.board;
    if (b[4] !== makePiece(WHITE, KING)) p.castling &= ~(WK | WQ);
    if (b[7] !== makePiece(WHITE, ROOK)) p.castling &= ~WK;
    if (b[0] !== makePiece(WHITE, ROOK)) p.castling &= ~WQ;
    if (b[116] !== makePiece(BLACK, KING)) p.castling &= ~(BK | BQ);
    if (b[119] !== makePiece(BLACK, ROOK)) p.castling &= ~BK;
    if (b[112] !== makePiece(BLACK, ROOK)) p.castling &= ~BQ;
    p.ep = ep && ep !== '-' ? parseSq(ep) : -1;
    p.halfmove = Number.parseInt(hm ?? '0', 10) || 0;
    p.fullmove = Number.parseInt(fm ?? '1', 10) || 1;
    if (p.isAttacked(p.kings[p.side ^ 1], p.side)) throw new Error('The side not to move is in check');
    p.computeHash();
    p.histLo = [p.hashLo];
    p.histHi = [p.hashHi];
    return p;
  }

  toFen(): string {
    let s = '';
    for (let r = 7; r >= 0; r--) {
      let empty = 0;
      for (let f = 0; f < 8; f++) {
        const pc = this.board[sq88(f, r)];
        if (!pc) {
          empty++;
          continue;
        }
        if (empty) {
          s += empty;
          empty = 0;
        }
        const ch = ' pnbrqk'[typeOf(pc)];
        s += colorOf(pc) === WHITE ? ch.toUpperCase() : ch;
      }
      if (empty) s += empty;
      if (r) s += '/';
    }
    let c = '';
    if (this.castling & WK) c += 'K';
    if (this.castling & WQ) c += 'Q';
    if (this.castling & BK) c += 'k';
    if (this.castling & BQ) c += 'q';
    return `${s} ${this.side === WHITE ? 'w' : 'b'} ${c || '-'} ${this.ep >= 0 ? sqName(this.ep) : '-'} ${this.halfmove} ${this.fullmove}`;
  }

  clone(): Position {
    const p = Position.fromFen(this.toFen());
    p.histLo = [...this.histLo];
    p.histHi = [...this.histHi];
    return p;
  }

  computeHash() {
    let lo = 0;
    let hi = 0;
    for (let sq = 0; sq < 128; sq++) {
      if (sq & 0x88) continue;
      const pc = this.board[sq];
      if (pc) {
        lo ^= Z_PIECE_LO[pc * 128 + sq];
        hi ^= Z_PIECE_HI[pc * 128 + sq];
      }
    }
    lo ^= Z_CASTLE_LO[this.castling];
    hi ^= Z_CASTLE_HI[this.castling];
    if (this.ep >= 0) {
      lo ^= Z_EP_LO[sqFile(this.ep)];
      hi ^= Z_EP_HI[sqFile(this.ep)];
    }
    if (this.side === BLACK) {
      lo ^= Z_SIDE_LO;
      hi ^= Z_SIDE_HI;
    }
    this.hashLo = lo;
    this.hashHi = hi;
  }

  // ------------------------------------------------------------------ attacks

  /** Is `sq` attacked by any piece of color `by`? */
  isAttacked(sq: number, by: number): boolean {
    const b = this.board;
    // Pawns: a white pawn on s attacks s+15 and s+17
    if (by === WHITE) {
      if (!((sq - 15) & 0x88) && b[sq - 15] === makePiece(WHITE, PAWN)) return true;
      if (!((sq - 17) & 0x88) && b[sq - 17] === makePiece(WHITE, PAWN)) return true;
    } else {
      if (!((sq + 15) & 0x88) && b[sq + 15] === makePiece(BLACK, PAWN)) return true;
      if (!((sq + 17) & 0x88) && b[sq + 17] === makePiece(BLACK, PAWN)) return true;
    }
    const knight = makePiece(by, KNIGHT);
    for (const o of KNIGHT_OFFSETS) {
      const t = sq + o;
      if (!(t & 0x88) && b[t] === knight) return true;
    }
    const king = makePiece(by, KING);
    for (const o of KING_OFFSETS) {
      const t = sq + o;
      if (!(t & 0x88) && b[t] === king) return true;
    }
    const bishop = makePiece(by, BISHOP);
    const rook = makePiece(by, ROOK);
    const queen = makePiece(by, QUEEN);
    for (const o of BISHOP_OFFSETS) {
      for (let t = sq + o; !(t & 0x88); t += o) {
        const pc = b[t];
        if (pc) {
          if (pc === bishop || pc === queen) return true;
          break;
        }
      }
    }
    for (const o of ROOK_OFFSETS) {
      for (let t = sq + o; !(t & 0x88); t += o) {
        const pc = b[t];
        if (pc) {
          if (pc === rook || pc === queen) return true;
          break;
        }
      }
    }
    return false;
  }

  /** Number of pieces of color `by` attacking `sq` (direct attacks only). */
  countAttackers(sq: number, by: number): number {
    const b = this.board;
    let n = 0;
    const pawn = makePiece(by, PAWN);
    const pOffs = by === WHITE ? [-15, -17] : [15, 17];
    for (const o of pOffs) if (!((sq + o) & 0x88) && b[sq + o] === pawn) n++;
    for (const o of KNIGHT_OFFSETS) if (!((sq + o) & 0x88) && b[sq + o] === makePiece(by, KNIGHT)) n++;
    for (const o of KING_OFFSETS) if (!((sq + o) & 0x88) && b[sq + o] === makePiece(by, KING)) n++;
    for (const o of BISHOP_OFFSETS)
      for (let t = sq + o; !(t & 0x88); t += o) {
        const pc = b[t];
        if (pc) {
          if (pc === makePiece(by, BISHOP) || pc === makePiece(by, QUEEN)) n++;
          break;
        }
      }
    for (const o of ROOK_OFFSETS)
      for (let t = sq + o; !(t & 0x88); t += o) {
        const pc = b[t];
        if (pc) {
          if (pc === makePiece(by, ROOK) || pc === makePiece(by, QUEEN)) n++;
          break;
        }
      }
    return n;
  }

  inCheck(): boolean {
    return this.isAttacked(this.kings[this.side], this.side ^ 1);
  }

  // ----------------------------------------------------------- move generation

  /**
   * Pseudo-legal moves: they follow piece movement rules but may leave the
   * king in check. `makeMove` rejects those. With `capturesOnly`, generates
   * captures and queen promotions (used by quiescence search).
   */
  generate(capturesOnly = false): number[] {
    const moves: number[] = [];
    const b = this.board;
    const us = this.side;
    const them = us ^ 1;
    const fwd = us === WHITE ? 16 : -16;
    const startRank = us === WHITE ? 1 : 6;
    const promoRank = us === WHITE ? 7 : 0;

    const addPawn = (from: number, to: number, flags: number) => {
      if (sqRank(to) === promoRank) {
        moves.push(encodeMove(from, to, QUEEN, flags));
        if (!capturesOnly) {
          moves.push(encodeMove(from, to, ROOK, flags));
          moves.push(encodeMove(from, to, BISHOP, flags));
          moves.push(encodeMove(from, to, KNIGHT, flags));
        }
      } else moves.push(encodeMove(from, to, 0, flags));
    };

    for (let from = 0; from < 128; from++) {
      if (from & 0x88) {
        from += 7;
        continue;
      }
      const pc = b[from];
      if (!pc || colorOf(pc) !== us) continue;
      const t = typeOf(pc);

      if (t === PAWN) {
        const one = from + fwd;
        if (!(one & 0x88) && !b[one]) {
          if (sqRank(one) === promoRank) addPawn(from, one, 0);
          else if (!capturesOnly) {
            moves.push(encodeMove(from, one));
            const two = one + fwd;
            if (sqRank(from) === startRank && !b[two]) moves.push(encodeMove(from, two, 0, FLAG_DOUBLE));
          }
        }
        for (const side of [-1, 1]) {
          const to = from + fwd + side;
          if (to & 0x88) continue;
          if (b[to] && colorOf(b[to]) === them) addPawn(from, to, 0);
          else if (to === this.ep) moves.push(encodeMove(from, to, 0, FLAG_EP));
        }
        continue;
      }

      const offsets =
        t === KNIGHT ? KNIGHT_OFFSETS : t === BISHOP ? BISHOP_OFFSETS : t === ROOK ? ROOK_OFFSETS : KING_OFFSETS;
      const slides = t === BISHOP || t === ROOK || t === QUEEN;
      for (const o of offsets) {
        for (let to = from + o; !(to & 0x88); to += o) {
          const target = b[to];
          if (target) {
            if (colorOf(target) === them) moves.push(encodeMove(from, to));
            break;
          }
          if (!capturesOnly) moves.push(encodeMove(from, to));
          if (!slides) break;
        }
      }
    }

    // Castling: squares between king and rook empty, and the king may not
    // start in, pass through, or land on an attacked square.
    if (!capturesOnly && this.castling) {
      if (us === WHITE) {
        if (this.castling & WK && !b[5] && !b[6] && !this.isAttacked(4, BLACK) && !this.isAttacked(5, BLACK) && !this.isAttacked(6, BLACK))
          moves.push(encodeMove(4, 6, 0, FLAG_CASTLE));
        if (this.castling & WQ && !b[3] && !b[2] && !b[1] && !this.isAttacked(4, BLACK) && !this.isAttacked(3, BLACK) && !this.isAttacked(2, BLACK))
          moves.push(encodeMove(4, 2, 0, FLAG_CASTLE));
      } else {
        if (this.castling & BK && !b[117] && !b[118] && !this.isAttacked(116, WHITE) && !this.isAttacked(117, WHITE) && !this.isAttacked(118, WHITE))
          moves.push(encodeMove(116, 118, 0, FLAG_CASTLE));
        if (this.castling & BQ && !b[115] && !b[114] && !b[113] && !this.isAttacked(116, WHITE) && !this.isAttacked(115, WHITE) && !this.isAttacked(114, WHITE))
          moves.push(encodeMove(116, 114, 0, FLAG_CASTLE));
      }
    }
    return moves;
  }

  legalMoves(): number[] {
    const out: number[] = [];
    for (const m of this.generate()) {
      if (this.makeMove(m)) {
        this.unmakeMove();
        out.push(m);
      }
    }
    return out;
  }

  // ------------------------------------------------------------ make / unmake

  private xorPiece(pc: number, sq: number) {
    this.hashLo ^= Z_PIECE_LO[pc * 128 + sq];
    this.hashHi ^= Z_PIECE_HI[pc * 128 + sq];
  }

  /** Plays a pseudo-legal move. Returns false (and undoes it) if illegal. */
  makeMove(m: number): boolean {
    const b = this.board;
    const from = moveFrom(m);
    const to = moveTo(m);
    const promo = movePromo(m);
    const flags = moveFlags(m);
    const piece = b[from];
    const us = this.side;
    const them = us ^ 1;

    let capSq = to;
    if (flags & FLAG_EP) capSq = to + (us === WHITE ? -16 : 16);
    const captured = b[capSq];

    const sp = this.sp++;
    this.uMove[sp] = m;
    this.uCaptured[sp] = captured;
    this.uCastling[sp] = this.castling;
    this.uEp[sp] = this.ep;
    this.uHalf[sp] = this.halfmove;
    this.uHashLo[sp] = this.hashLo;
    this.uHashHi[sp] = this.hashHi;

    if (this.ep >= 0) {
      this.hashLo ^= Z_EP_LO[sqFile(this.ep)];
      this.hashHi ^= Z_EP_HI[sqFile(this.ep)];
    }
    this.hashLo ^= Z_CASTLE_LO[this.castling];
    this.hashHi ^= Z_CASTLE_HI[this.castling];

    if (captured) {
      b[capSq] = 0;
      this.xorPiece(captured, capSq);
    }
    b[from] = 0;
    this.xorPiece(piece, from);
    const placed = promo ? makePiece(us, promo) : piece;
    b[to] = placed;
    this.xorPiece(placed, to);

    if (flags & FLAG_CASTLE) {
      const rook = makePiece(us, ROOK);
      const [rFrom, rTo] = sqFile(to) === 6 ? [to + 1, to - 1] : [to - 2, to + 1];
      b[rFrom] = 0;
      b[rTo] = rook;
      this.xorPiece(rook, rFrom);
      this.xorPiece(rook, rTo);
    }
    if (typeOf(piece) === KING) this.kings[us] = to;

    this.castling &= CASTLE_MASK[from] & CASTLE_MASK[to];
    this.hashLo ^= Z_CASTLE_LO[this.castling];
    this.hashHi ^= Z_CASTLE_HI[this.castling];

    this.ep = flags & FLAG_DOUBLE ? (from + to) >> 1 : -1;
    if (this.ep >= 0) {
      this.hashLo ^= Z_EP_LO[sqFile(this.ep)];
      this.hashHi ^= Z_EP_HI[sqFile(this.ep)];
    }

    this.halfmove = typeOf(piece) === PAWN || captured ? 0 : this.halfmove + 1;
    if (us === BLACK) this.fullmove++;
    this.side = them;
    this.hashLo ^= Z_SIDE_LO;
    this.hashHi ^= Z_SIDE_HI;
    this.histLo.push(this.hashLo);
    this.histHi.push(this.hashHi);

    if (this.isAttacked(this.kings[us], them)) {
      this.unmakeMove();
      return false;
    }
    return true;
  }

  unmakeMove() {
    const sp = --this.sp;
    const m = this.uMove[sp];
    const b = this.board;
    this.histLo.pop();
    this.histHi.pop();
    this.side ^= 1;
    const us = this.side;
    if (us === BLACK) this.fullmove--;
    this.castling = this.uCastling[sp];
    this.ep = this.uEp[sp];
    this.halfmove = this.uHalf[sp];
    this.hashLo = this.uHashLo[sp];
    this.hashHi = this.uHashHi[sp];
    if (m === 0) return; // null move

    const from = moveFrom(m);
    const to = moveTo(m);
    const flags = moveFlags(m);
    const placed = b[to];
    const piece = movePromo(m) ? makePiece(us, PAWN) : placed;
    b[from] = piece;
    b[to] = 0;
    const captured = this.uCaptured[sp];
    if (captured) b[flags & FLAG_EP ? to + (us === WHITE ? -16 : 16) : to] = captured;
    if (flags & FLAG_CASTLE) {
      const [rFrom, rTo] = sqFile(to) === 6 ? [to + 1, to - 1] : [to - 2, to + 1];
      b[rFrom] = b[rTo];
      b[rTo] = 0;
    }
    if (typeOf(piece) === KING) this.kings[us] = from;
  }

  /** "Pass" the move — used by null-move pruning in the search. */
  makeNull() {
    const sp = this.sp++;
    this.uMove[sp] = 0;
    this.uCaptured[sp] = 0;
    this.uCastling[sp] = this.castling;
    this.uEp[sp] = this.ep;
    this.uHalf[sp] = this.halfmove;
    this.uHashLo[sp] = this.hashLo;
    this.uHashHi[sp] = this.hashHi;
    if (this.ep >= 0) {
      this.hashLo ^= Z_EP_LO[sqFile(this.ep)];
      this.hashHi ^= Z_EP_HI[sqFile(this.ep)];
    }
    this.ep = -1;
    this.halfmove = 0;
    if (this.side === BLACK) this.fullmove++;
    this.side ^= 1;
    this.hashLo ^= Z_SIDE_LO;
    this.hashHi ^= Z_SIDE_HI;
    this.histLo.push(this.hashLo);
    this.histHi.push(this.hashHi);
  }

  unmakeNull() {
    this.unmakeMove();
  }

  // ------------------------------------------------------------- game status

  /** Has the current position occurred before since the last irreversible move? */
  isRepetition(): boolean {
    const n = this.histLo.length - 1;
    for (let i = n - 2; i >= 0 && i >= n - this.halfmove; i -= 2)
      if (this.histLo[i] === this.hashLo && this.histHi[i] === this.hashHi) return true;
    return false;
  }

  repetitionCount(): number {
    let count = 0;
    for (let i = 0; i < this.histLo.length; i++)
      if (this.histLo[i] === this.hashLo && this.histHi[i] === this.hashHi) count++;
    return count;
  }

  insufficientMaterial(): boolean {
    let minors = 0;
    for (let sq = 0; sq < 128; sq++) {
      if (sq & 0x88) continue;
      const t = typeOf(this.board[sq]);
      if (t === PAWN || t === ROOK || t === QUEEN) return false;
      if (t === KNIGHT || t === BISHOP) minors++;
    }
    return minors <= 1;
  }

  hasNonPawnMaterial(color: number): boolean {
    for (let sq = 0; sq < 128; sq++) {
      if (sq & 0x88) continue;
      const pc = this.board[sq];
      if (pc && colorOf(pc) === color) {
        const t = typeOf(pc);
        if (t !== PAWN && t !== KING) return true;
      }
    }
    return false;
  }

  // -------------------------------------------------------------- notation

  /** Standard Algebraic Notation for a legal move in this position. */
  toSan(m: number, legal = this.legalMoves()): string {
    const from = moveFrom(m);
    const to = moveTo(m);
    const pc = this.board[from];
    const t = typeOf(pc);
    let san: string;
    if (moveFlags(m) & FLAG_CASTLE) {
      san = sqFile(to) === 6 ? 'O-O' : 'O-O-O';
    } else {
      const capture = this.board[to] !== 0 || (moveFlags(m) & FLAG_EP) !== 0;
      if (t === PAWN) {
        san = (capture ? 'abcdefgh'[sqFile(from)] + 'x' : '') + sqName(to);
        if (movePromo(m)) san += '=' + ' PNBRQK'[movePromo(m)];
      } else {
        san = ' PNBRQK'[t];
        const rivals = legal.filter(
          (o) => o !== m && moveTo(o) === to && this.board[moveFrom(o)] === pc,
        );
        if (rivals.length) {
          const sameFile = rivals.some((o) => sqFile(moveFrom(o)) === sqFile(from));
          const sameRank = rivals.some((o) => sqRank(moveFrom(o)) === sqRank(from));
          if (!sameFile) san += 'abcdefgh'[sqFile(from)];
          else if (!sameRank) san += sqRank(from) + 1;
          else san += sqName(from);
        }
        san += (capture ? 'x' : '') + sqName(to);
      }
    }
    if (this.makeMove(m)) {
      if (this.inCheck()) san += this.legalMoves().length === 0 ? '#' : '+';
      this.unmakeMove();
    }
    return san;
  }

  /** Find the legal move matching a UCI string like "e2e4" or "e7e8q". */
  parseUci(uci: string): number {
    for (const m of this.legalMoves()) if (moveToUci(m) === uci) return m;
    return 0;
  }
}
