package com.insidechess.engine;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * Board representation: 0x88.
 *
 * <p>The board is a 128-slot array. Square index = rank * 16 + file. The right half of every row
 * (files 8..15) is unused, so {@code sq & 0x88} is non-zero for any square that is off the board.
 * That makes "did this ray fall off the edge?" a single bitwise test, which keeps move generation
 * simple.
 */
public final class Position {
  public static final int WHITE = 0;
  public static final int BLACK = 1;

  public static final int PAWN = 1;
  public static final int KNIGHT = 2;
  public static final int BISHOP = 3;
  public static final int ROOK = 4;
  public static final int QUEEN = 5;
  public static final int KING = 6;

  // Castling right bits
  public static final int WK = 1;
  public static final int WQ = 2;
  public static final int BK = 4;
  public static final int BQ = 8;

  // Move flags
  public static final int FLAG_EP = 1;
  public static final int FLAG_CASTLE = 2;
  public static final int FLAG_DOUBLE = 4;

  public static final String START_FEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

  public static final int[] KNIGHT_OFFSETS = {33, 31, 18, 14, -33, -31, -18, -14};
  public static final int[] KING_OFFSETS = {1, -1, 16, -16, 15, 17, -15, -17};
  public static final int[] BISHOP_OFFSETS = {15, 17, -15, -17};
  public static final int[] ROOK_OFFSETS = {1, -1, 16, -16};

  /** A piece is (color << 3) | type. 0 means empty. */
  public static int makePiece(int color, int type) {
    return (color << 3) | type;
  }

  public static int typeOf(int p) {
    return p & 7;
  }

  public static int colorOf(int p) {
    return p >> 3;
  }

  /**
   * A move is packed into one integer: bits 0-6 from square, bits 7-13 to square, bits 14-16
   * promotion piece type (0 = none), bits 17-19 flags.
   */
  public static int encodeMove(int from, int to, int promo, int flags) {
    return from | (to << 7) | (promo << 14) | (flags << 17);
  }

  public static int encodeMove(int from, int to) {
    return from | (to << 7);
  }

  public static int moveFrom(int m) {
    return m & 127;
  }

  public static int moveTo(int m) {
    return (m >> 7) & 127;
  }

  public static int movePromo(int m) {
    return (m >> 14) & 7;
  }

  public static int moveFlags(int m) {
    return (m >> 17) & 7;
  }

  public static int sqFile(int sq) {
    return sq & 7;
  }

  public static int sqRank(int sq) {
    return sq >> 4;
  }

  public static int sq88(int file, int rank) {
    return rank * 16 + file;
  }

  public static String sqName(int sq) {
    return "" + "abcdefgh".charAt(sqFile(sq)) + (sqRank(sq) + 1);
  }

  public static int parseSq(String s) {
    if (s.length() < 2) return -1;
    int f = s.charAt(0) - 'a';
    int r = s.charAt(1) - '1';
    if (f < 0 || f > 7 || r < 0 || r > 7) return -1;
    return sq88(f, r);
  }

  public static String moveToUci(int m) {
    String s = sqName(moveFrom(m)) + sqName(moveTo(m));
    if (movePromo(m) != 0) s += " pnbrqk".charAt(movePromo(m));
    return s;
  }

  // Castling rights survive a move only if neither the from- nor to-square touches a king or rook
  // home square.
  private static final int[] CASTLE_MASK = new int[128];

  // Zobrist hashing: every (piece, square), side, castling state and en-passant file gets a random
  // 64-bit key. The position hash is the XOR of the keys that apply, and is updated incrementally.
  private static final long[] Z_PIECE = new long[16 * 128];
  private static final long[] Z_CASTLE = new long[16];
  private static final long[] Z_EP = new long[8];
  private static final long Z_SIDE;

  static {
    Arrays.fill(CASTLE_MASK, 15);
    CASTLE_MASK[0] = 15 & ~WQ;
    CASTLE_MASK[4] = 15 & ~(WK | WQ);
    CASTLE_MASK[7] = 15 & ~WK;
    CASTLE_MASK[112] = 15 & ~BQ;
    CASTLE_MASK[116] = 15 & ~(BK | BQ);
    CASTLE_MASK[119] = 15 & ~BK;

    long[] seed = {0xc0ffeeL};
    for (int i = 0; i < Z_PIECE.length; i++) Z_PIECE[i] = splitmix64(seed);
    for (int i = 0; i < Z_CASTLE.length; i++) Z_CASTLE[i] = splitmix64(seed);
    for (int i = 0; i < Z_EP.length; i++) Z_EP[i] = splitmix64(seed);
    Z_SIDE = splitmix64(seed);
  }

  /** Small fixed-seed random number generator, so hashes are the same on every run. */
  private static long splitmix64(long[] state) {
    long z = (state[0] += 0x9e3779b97f4a7c15L);
    z = (z ^ (z >>> 30)) * 0xbf58476d1ce4e5b9L;
    z = (z ^ (z >>> 27)) * 0x94d049bb133111ebL;
    return z ^ (z >>> 31);
  }

  private static final int STACK = 4096;

  public final int[] board = new int[128];
  public int side = WHITE;
  public int castling = 0;
  public int ep = -1;
  public int halfmove = 0;
  public int fullmove = 1;
  public final int[] kings = new int[2];
  public long hash = 0;

  // Undo stack (parallel arrays avoid allocating an object per move)
  private int sp = 0;
  private final int[] uMove = new int[STACK];
  private final int[] uCaptured = new int[STACK];
  private final int[] uCastling = new int[STACK];
  private final int[] uEp = new int[STACK];
  private final int[] uHalf = new int[STACK];
  private final long[] uHash = new long[STACK];

  /** Hashes of every position reached so far, for repetition detection. */
  private long[] hist = new long[256];

  private int histLen = 0;

  private void pushHist(long h) {
    if (histLen == hist.length) hist = Arrays.copyOf(hist, hist.length * 2);
    hist[histLen++] = h;
  }

  public static Position fromFen(String fen) {
    Position p = new Position();
    String[] parts = fen.trim().split("\\s+");
    if (parts.length < 4) throw new IllegalArgumentException("FEN needs at least 4 fields");
    String placement = parts[0];
    String side = parts[1];
    String castle = parts[2];
    String ep = parts[3];
    int rank = 7;
    int file = 0;
    int[] kingCount = new int[2];
    for (char ch : placement.toCharArray()) {
      if (ch == '/') {
        if (file != 8) throw new IllegalArgumentException("Rank " + (rank + 1) + " does not have 8 squares");
        rank--;
        file = 0;
      } else if (ch >= '1' && ch <= '8') {
        file += ch - '0';
      } else {
        int type = "pnbrqk".indexOf(Character.toLowerCase(ch)) + 1;
        if (type == 0 || file > 7 || rank < 0)
          throw new IllegalArgumentException("Bad character \"" + ch + "\" in FEN");
        int color = Character.isUpperCase(ch) ? WHITE : BLACK;
        int sq = sq88(file, rank);
        p.board[sq] = makePiece(color, type);
        if (type == KING) {
          p.kings[color] = sq;
          kingCount[color]++;
        }
        file++;
      }
    }
    if (rank != 0 || file != 8) throw new IllegalArgumentException("FEN board must have 8 ranks of 8 squares");
    if (kingCount[0] != 1 || kingCount[1] != 1)
      throw new IllegalArgumentException("Each side needs exactly one king");
    if (!side.equals("w") && !side.equals("b"))
      throw new IllegalArgumentException("Side to move must be \"w\" or \"b\"");
    p.side = side.equals("b") ? BLACK : WHITE;
    for (char c : castle.toCharArray()) {
      if (c == 'K') p.castling |= WK;
      else if (c == 'Q') p.castling |= WQ;
      else if (c == 'k') p.castling |= BK;
      else if (c == 'q') p.castling |= BQ;
    }
    // Drop castling rights the board can't support
    int[] b = p.board;
    if (b[4] != makePiece(WHITE, KING)) p.castling &= ~(WK | WQ);
    if (b[7] != makePiece(WHITE, ROOK)) p.castling &= ~WK;
    if (b[0] != makePiece(WHITE, ROOK)) p.castling &= ~WQ;
    if (b[116] != makePiece(BLACK, KING)) p.castling &= ~(BK | BQ);
    if (b[119] != makePiece(BLACK, ROOK)) p.castling &= ~BK;
    if (b[112] != makePiece(BLACK, ROOK)) p.castling &= ~BQ;
    p.ep = !ep.equals("-") ? parseSq(ep) : -1;
    p.halfmove = parts.length > 4 ? parseIntOr(parts[4], 0) : 0;
    p.fullmove = parts.length > 5 ? parseIntOr(parts[5], 1) : 1;
    if (p.fullmove < 1) p.fullmove = 1;
    if (p.isAttacked(p.kings[p.side ^ 1], p.side))
      throw new IllegalArgumentException("The side not to move is in check");
    p.computeHash();
    p.pushHist(p.hash);
    return p;
  }

  private static int parseIntOr(String s, int dflt) {
    try {
      return Integer.parseInt(s);
    } catch (NumberFormatException e) {
      return dflt;
    }
  }

  public String toFen() {
    StringBuilder s = new StringBuilder();
    for (int r = 7; r >= 0; r--) {
      int empty = 0;
      for (int f = 0; f < 8; f++) {
        int pc = board[sq88(f, r)];
        if (pc == 0) {
          empty++;
          continue;
        }
        if (empty > 0) {
          s.append(empty);
          empty = 0;
        }
        char ch = " pnbrqk".charAt(typeOf(pc));
        s.append(colorOf(pc) == WHITE ? Character.toUpperCase(ch) : ch);
      }
      if (empty > 0) s.append(empty);
      if (r > 0) s.append('/');
    }
    StringBuilder c = new StringBuilder();
    if ((castling & WK) != 0) c.append('K');
    if ((castling & WQ) != 0) c.append('Q');
    if ((castling & BK) != 0) c.append('k');
    if ((castling & BQ) != 0) c.append('q');
    return s + " " + (side == WHITE ? "w" : "b") + " " + (c.length() > 0 ? c : "-") + " "
        + (ep >= 0 ? sqName(ep) : "-") + " " + halfmove + " " + fullmove;
  }

  public Position copy() {
    Position p = fromFen(toFen());
    p.hist = Arrays.copyOf(hist, hist.length);
    p.histLen = histLen;
    return p;
  }

  public void computeHash() {
    long h = 0;
    for (int sq = 0; sq < 128; sq++) {
      if ((sq & 0x88) != 0) continue;
      int pc = board[sq];
      if (pc != 0) h ^= Z_PIECE[pc * 128 + sq];
    }
    h ^= Z_CASTLE[castling];
    if (ep >= 0) h ^= Z_EP[sqFile(ep)];
    if (side == BLACK) h ^= Z_SIDE;
    hash = h;
  }

  // ------------------------------------------------------------------ attacks

  /** Is {@code sq} attacked by any piece of color {@code by}? */
  public boolean isAttacked(int sq, int by) {
    int[] b = board;
    // Pawns: a white pawn on s attacks s+15 and s+17
    if (by == WHITE) {
      int wp = makePiece(WHITE, PAWN);
      if (((sq - 15) & 0x88) == 0 && b[sq - 15] == wp) return true;
      if (((sq - 17) & 0x88) == 0 && b[sq - 17] == wp) return true;
    } else {
      int bp = makePiece(BLACK, PAWN);
      if (((sq + 15) & 0x88) == 0 && b[sq + 15] == bp) return true;
      if (((sq + 17) & 0x88) == 0 && b[sq + 17] == bp) return true;
    }
    int knight = makePiece(by, KNIGHT);
    for (int o : KNIGHT_OFFSETS) {
      int t = sq + o;
      if ((t & 0x88) == 0 && b[t] == knight) return true;
    }
    int king = makePiece(by, KING);
    for (int o : KING_OFFSETS) {
      int t = sq + o;
      if ((t & 0x88) == 0 && b[t] == king) return true;
    }
    int bishop = makePiece(by, BISHOP);
    int rook = makePiece(by, ROOK);
    int queen = makePiece(by, QUEEN);
    for (int o : BISHOP_OFFSETS) {
      for (int t = sq + o; (t & 0x88) == 0; t += o) {
        int pc = b[t];
        if (pc != 0) {
          if (pc == bishop || pc == queen) return true;
          break;
        }
      }
    }
    for (int o : ROOK_OFFSETS) {
      for (int t = sq + o; (t & 0x88) == 0; t += o) {
        int pc = b[t];
        if (pc != 0) {
          if (pc == rook || pc == queen) return true;
          break;
        }
      }
    }
    return false;
  }

  /** Number of pieces of color {@code by} attacking {@code sq} (direct attacks only). */
  public int countAttackers(int sq, int by) {
    int[] b = board;
    int n = 0;
    int pawn = makePiece(by, PAWN);
    int[] pOffs = by == WHITE ? new int[] {-15, -17} : new int[] {15, 17};
    for (int o : pOffs) if (((sq + o) & 0x88) == 0 && b[sq + o] == pawn) n++;
    for (int o : KNIGHT_OFFSETS) if (((sq + o) & 0x88) == 0 && b[sq + o] == makePiece(by, KNIGHT)) n++;
    for (int o : KING_OFFSETS) if (((sq + o) & 0x88) == 0 && b[sq + o] == makePiece(by, KING)) n++;
    for (int o : BISHOP_OFFSETS)
      for (int t = sq + o; (t & 0x88) == 0; t += o) {
        int pc = b[t];
        if (pc != 0) {
          if (pc == makePiece(by, BISHOP) || pc == makePiece(by, QUEEN)) n++;
          break;
        }
      }
    for (int o : ROOK_OFFSETS)
      for (int t = sq + o; (t & 0x88) == 0; t += o) {
        int pc = b[t];
        if (pc != 0) {
          if (pc == makePiece(by, ROOK) || pc == makePiece(by, QUEEN)) n++;
          break;
        }
      }
    return n;
  }

  public boolean inCheck() {
    return isAttacked(kings[side], side ^ 1);
  }

  // ----------------------------------------------------------- move generation

  /** A growable list of moves without boxing. */
  public static final class MoveList {
    public int[] moves = new int[64];
    public int size = 0;

    void add(int m) {
      if (size == moves.length) moves = Arrays.copyOf(moves, size * 2);
      moves[size++] = m;
    }

    public int get(int i) {
      return moves[i];
    }

    public boolean contains(int m) {
      for (int i = 0; i < size; i++) if (moves[i] == m) return true;
      return false;
    }

    public List<Integer> toList() {
      List<Integer> out = new ArrayList<>(size);
      for (int i = 0; i < size; i++) out.add(moves[i]);
      return out;
    }
  }

  private void addPawn(MoveList moves, int from, int to, int flags, int promoRank, boolean capturesOnly) {
    if (sqRank(to) == promoRank) {
      moves.add(encodeMove(from, to, QUEEN, flags));
      if (!capturesOnly) {
        moves.add(encodeMove(from, to, ROOK, flags));
        moves.add(encodeMove(from, to, BISHOP, flags));
        moves.add(encodeMove(from, to, KNIGHT, flags));
      }
    } else moves.add(encodeMove(from, to, 0, flags));
  }

  /**
   * Pseudo-legal moves: they follow piece movement rules but may leave the king in check. {@link
   * #makeMove} rejects those. With {@code capturesOnly}, generates captures and queen promotions
   * (used by quiescence search).
   */
  public MoveList generate(boolean capturesOnly) {
    MoveList moves = new MoveList();
    int[] b = board;
    int us = side;
    int them = us ^ 1;
    int fwd = us == WHITE ? 16 : -16;
    int startRank = us == WHITE ? 1 : 6;
    int promoRank = us == WHITE ? 7 : 0;

    for (int from = 0; from < 128; from++) {
      if ((from & 0x88) != 0) {
        from += 7;
        continue;
      }
      int pc = b[from];
      if (pc == 0 || colorOf(pc) != us) continue;
      int t = typeOf(pc);

      if (t == PAWN) {
        int one = from + fwd;
        if ((one & 0x88) == 0 && b[one] == 0) {
          if (sqRank(one) == promoRank) addPawn(moves, from, one, 0, promoRank, capturesOnly);
          else if (!capturesOnly) {
            moves.add(encodeMove(from, one));
            int two = one + fwd;
            if (sqRank(from) == startRank && b[two] == 0) moves.add(encodeMove(from, two, 0, FLAG_DOUBLE));
          }
        }
        for (int dx = -1; dx <= 1; dx += 2) {
          int to = from + fwd + dx;
          if ((to & 0x88) != 0) continue;
          if (b[to] != 0 && colorOf(b[to]) == them) addPawn(moves, from, to, 0, promoRank, capturesOnly);
          else if (to == ep) moves.add(encodeMove(from, to, 0, FLAG_EP));
        }
        continue;
      }

      int[] offsets =
          t == KNIGHT ? KNIGHT_OFFSETS : t == BISHOP ? BISHOP_OFFSETS : t == ROOK ? ROOK_OFFSETS : KING_OFFSETS;
      boolean slides = t == BISHOP || t == ROOK || t == QUEEN;
      for (int o : offsets) {
        for (int to = from + o; (to & 0x88) == 0; to += o) {
          int target = b[to];
          if (target != 0) {
            if (colorOf(target) == them) moves.add(encodeMove(from, to));
            break;
          }
          if (!capturesOnly) moves.add(encodeMove(from, to));
          if (!slides) break;
        }
      }
    }

    // Castling: squares between king and rook empty, and the king may not start in, pass through,
    // or land on an attacked square.
    if (!capturesOnly && castling != 0) {
      if (us == WHITE) {
        if ((castling & WK) != 0 && b[5] == 0 && b[6] == 0 && !isAttacked(4, BLACK) && !isAttacked(5, BLACK)
            && !isAttacked(6, BLACK)) moves.add(encodeMove(4, 6, 0, FLAG_CASTLE));
        if ((castling & WQ) != 0 && b[3] == 0 && b[2] == 0 && b[1] == 0 && !isAttacked(4, BLACK)
            && !isAttacked(3, BLACK) && !isAttacked(2, BLACK)) moves.add(encodeMove(4, 2, 0, FLAG_CASTLE));
      } else {
        if ((castling & BK) != 0 && b[117] == 0 && b[118] == 0 && !isAttacked(116, WHITE)
            && !isAttacked(117, WHITE) && !isAttacked(118, WHITE)) moves.add(encodeMove(116, 118, 0, FLAG_CASTLE));
        if ((castling & BQ) != 0 && b[115] == 0 && b[114] == 0 && b[113] == 0 && !isAttacked(116, WHITE)
            && !isAttacked(115, WHITE) && !isAttacked(114, WHITE)) moves.add(encodeMove(116, 114, 0, FLAG_CASTLE));
      }
    }
    return moves;
  }

  public MoveList generate() {
    return generate(false);
  }

  public MoveList legalMoves() {
    MoveList pseudo = generate(false);
    MoveList out = new MoveList();
    for (int i = 0; i < pseudo.size; i++) {
      int m = pseudo.moves[i];
      if (makeMove(m)) {
        unmakeMove();
        out.add(m);
      }
    }
    return out;
  }

  // ------------------------------------------------------------ make / unmake

  /** Plays a pseudo-legal move. Returns false (and undoes it) if illegal. */
  public boolean makeMove(int m) {
    int[] b = board;
    int from = moveFrom(m);
    int to = moveTo(m);
    int promo = movePromo(m);
    int flags = moveFlags(m);
    int piece = b[from];
    int us = side;
    int them = us ^ 1;

    int capSq = to;
    if ((flags & FLAG_EP) != 0) capSq = to + (us == WHITE ? -16 : 16);
    int captured = b[capSq];

    int s = sp++;
    uMove[s] = m;
    uCaptured[s] = captured;
    uCastling[s] = castling;
    uEp[s] = ep;
    uHalf[s] = halfmove;
    uHash[s] = hash;

    if (ep >= 0) hash ^= Z_EP[sqFile(ep)];
    hash ^= Z_CASTLE[castling];

    if (captured != 0) {
      b[capSq] = 0;
      hash ^= Z_PIECE[captured * 128 + capSq];
    }
    b[from] = 0;
    hash ^= Z_PIECE[piece * 128 + from];
    int placed = promo != 0 ? makePiece(us, promo) : piece;
    b[to] = placed;
    hash ^= Z_PIECE[placed * 128 + to];

    if ((flags & FLAG_CASTLE) != 0) {
      int rook = makePiece(us, ROOK);
      int rFrom = sqFile(to) == 6 ? to + 1 : to - 2;
      int rTo = sqFile(to) == 6 ? to - 1 : to + 1;
      b[rFrom] = 0;
      b[rTo] = rook;
      hash ^= Z_PIECE[rook * 128 + rFrom];
      hash ^= Z_PIECE[rook * 128 + rTo];
    }
    if (typeOf(piece) == KING) kings[us] = to;

    castling &= CASTLE_MASK[from] & CASTLE_MASK[to];
    hash ^= Z_CASTLE[castling];

    ep = (flags & FLAG_DOUBLE) != 0 ? (from + to) >> 1 : -1;
    if (ep >= 0) hash ^= Z_EP[sqFile(ep)];

    halfmove = typeOf(piece) == PAWN || captured != 0 ? 0 : halfmove + 1;
    if (us == BLACK) fullmove++;
    side = them;
    hash ^= Z_SIDE;
    pushHist(hash);

    if (isAttacked(kings[us], them)) {
      unmakeMove();
      return false;
    }
    return true;
  }

  public void unmakeMove() {
    int s = --sp;
    int m = uMove[s];
    int[] b = board;
    histLen--;
    side ^= 1;
    int us = side;
    if (us == BLACK) fullmove--;
    castling = uCastling[s];
    ep = uEp[s];
    halfmove = uHalf[s];
    hash = uHash[s];
    if (m == 0) return; // null move

    int from = moveFrom(m);
    int to = moveTo(m);
    int flags = moveFlags(m);
    int placed = b[to];
    int piece = movePromo(m) != 0 ? makePiece(us, PAWN) : placed;
    b[from] = piece;
    b[to] = 0;
    int captured = uCaptured[s];
    if (captured != 0) b[(flags & FLAG_EP) != 0 ? to + (us == WHITE ? -16 : 16) : to] = captured;
    if ((flags & FLAG_CASTLE) != 0) {
      int rFrom = sqFile(to) == 6 ? to + 1 : to - 2;
      int rTo = sqFile(to) == 6 ? to - 1 : to + 1;
      b[rFrom] = b[rTo];
      b[rTo] = 0;
    }
    if (typeOf(piece) == KING) kings[us] = from;
  }

  /** "Pass" the move — used by null-move pruning in the search. */
  public void makeNull() {
    int s = sp++;
    uMove[s] = 0;
    uCaptured[s] = 0;
    uCastling[s] = castling;
    uEp[s] = ep;
    uHalf[s] = halfmove;
    uHash[s] = hash;
    if (ep >= 0) hash ^= Z_EP[sqFile(ep)];
    ep = -1;
    halfmove = 0;
    if (side == BLACK) fullmove++;
    side ^= 1;
    hash ^= Z_SIDE;
    pushHist(hash);
  }

  public void unmakeNull() {
    unmakeMove();
  }

  // ------------------------------------------------------------- game status

  /** Has the current position occurred before since the last irreversible move? */
  public boolean isRepetition() {
    int n = histLen - 1;
    for (int i = n - 2; i >= 0 && i >= n - halfmove; i -= 2) if (hist[i] == hash) return true;
    return false;
  }

  public int repetitionCount() {
    int count = 0;
    for (int i = 0; i < histLen; i++) if (hist[i] == hash) count++;
    return count;
  }

  public boolean insufficientMaterial() {
    int minors = 0;
    for (int sq = 0; sq < 128; sq++) {
      if ((sq & 0x88) != 0) continue;
      int t = typeOf(board[sq]);
      if (t == PAWN || t == ROOK || t == QUEEN) return false;
      if (t == KNIGHT || t == BISHOP) minors++;
    }
    return minors <= 1;
  }

  public boolean hasNonPawnMaterial(int color) {
    for (int sq = 0; sq < 128; sq++) {
      if ((sq & 0x88) != 0) continue;
      int pc = board[sq];
      if (pc != 0 && colorOf(pc) == color) {
        int t = typeOf(pc);
        if (t != PAWN && t != KING) return true;
      }
    }
    return false;
  }

  // -------------------------------------------------------------- notation

  public String toSan(int m) {
    return toSan(m, legalMoves());
  }

  /** Standard Algebraic Notation for a legal move in this position. */
  public String toSan(int m, MoveList legal) {
    int from = moveFrom(m);
    int to = moveTo(m);
    int pc = board[from];
    int t = typeOf(pc);
    StringBuilder san = new StringBuilder();
    if ((moveFlags(m) & FLAG_CASTLE) != 0) {
      san.append(sqFile(to) == 6 ? "O-O" : "O-O-O");
    } else {
      boolean capture = board[to] != 0 || (moveFlags(m) & FLAG_EP) != 0;
      if (t == PAWN) {
        if (capture) san.append("abcdefgh".charAt(sqFile(from))).append('x');
        san.append(sqName(to));
        if (movePromo(m) != 0) san.append('=').append(" PNBRQK".charAt(movePromo(m)));
      } else {
        san.append(" PNBRQK".charAt(t));
        boolean rivals = false;
        boolean sameFile = false;
        boolean sameRank = false;
        for (int i = 0; i < legal.size; i++) {
          int o = legal.moves[i];
          if (o != m && moveTo(o) == to && board[moveFrom(o)] == pc) {
            rivals = true;
            if (sqFile(moveFrom(o)) == sqFile(from)) sameFile = true;
            if (sqRank(moveFrom(o)) == sqRank(from)) sameRank = true;
          }
        }
        if (rivals) {
          if (!sameFile) san.append("abcdefgh".charAt(sqFile(from)));
          else if (!sameRank) san.append(sqRank(from) + 1);
          else san.append(sqName(from));
        }
        if (capture) san.append('x');
        san.append(sqName(to));
      }
    }
    if (makeMove(m)) {
      if (inCheck()) san.append(legalMoves().size == 0 ? '#' : '+');
      unmakeMove();
    }
    return san.toString();
  }

  /** Find the legal move matching a UCI string like "e2e4" or "e7e8q", or 0. */
  public int parseUci(String uci) {
    MoveList legal = legalMoves();
    for (int i = 0; i < legal.size; i++) if (moveToUci(legal.moves[i]).equals(uci)) return legal.moves[i];
    return 0;
  }
}
