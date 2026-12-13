package com.insidechess.engine;

import static com.insidechess.engine.Position.*;

/**
 * Static evaluation: "how good is this position, without looking ahead?"
 *
 * <p>Score is in centipawns (100 = one pawn). Every term is computed twice, for the middlegame (mg)
 * and the endgame (eg), then blended by game phase: with all pieces on the board we use mg, with
 * only kings and pawns we use eg. This is called a "tapered" evaluation.
 */
public final class Evaluate {
  private Evaluate() {}

  public static final int[] PIECE_VALUE = {0, 100, 320, 330, 500, 900, 0};
  private static final int[] PHASE_WEIGHT = {0, 0, 1, 1, 2, 4, 0};
  public static final int MAX_PHASE = 24;

  // Piece-square tables, written as you see the board from White's side (first row = rank 8).
  // Black uses the same tables mirrored.
  private static final int[] PST_PAWN_MG = {
     0,  0,  0,  0,  0,  0,  0,  0,
    50, 50, 50, 50, 50, 50, 50, 50,
    10, 10, 20, 30, 30, 20, 10, 10,
     5,  5, 10, 25, 25, 10,  5,  5,
     0,  0,  0, 20, 20,  0,  0,  0,
     5, -5,-10,  0,  0,-10, -5,  5,
     5, 10, 10,-20,-20, 10, 10,  5,
     0,  0,  0,  0,  0,  0,  0,  0,
  };
  private static final int[] PST_PAWN_EG = {
     0,  0,  0,  0,  0,  0,  0,  0,
    80, 80, 80, 80, 80, 80, 80, 80,
    50, 50, 50, 50, 50, 50, 50, 50,
    30, 30, 30, 30, 30, 30, 30, 30,
    15, 15, 15, 15, 15, 15, 15, 15,
     5,  5,  5,  5,  5,  5,  5,  5,
     0,  0,  0,  0,  0,  0,  0,  0,
     0,  0,  0,  0,  0,  0,  0,  0,
  };
  private static final int[] PST_KNIGHT = {
    -50,-40,-30,-30,-30,-30,-40,-50,
    -40,-20,  0,  0,  0,  0,-20,-40,
    -30,  0, 10, 15, 15, 10,  0,-30,
    -30,  5, 15, 20, 20, 15,  5,-30,
    -30,  0, 15, 20, 20, 15,  0,-30,
    -30,  5, 10, 15, 15, 10,  5,-30,
    -40,-20,  0,  5,  5,  0,-20,-40,
    -50,-40,-30,-30,-30,-30,-40,-50,
  };
  private static final int[] PST_BISHOP = {
    -20,-10,-10,-10,-10,-10,-10,-20,
    -10,  0,  0,  0,  0,  0,  0,-10,
    -10,  0,  5, 10, 10,  5,  0,-10,
    -10,  5,  5, 10, 10,  5,  5,-10,
    -10,  0, 10, 10, 10, 10,  0,-10,
    -10, 10, 10, 10, 10, 10, 10,-10,
    -10,  5,  0,  0,  0,  0,  5,-10,
    -20,-10,-10,-10,-10,-10,-10,-20,
  };
  private static final int[] PST_ROOK = {
     0,  0,  0,  0,  0,  0,  0,  0,
     5, 10, 10, 10, 10, 10, 10,  5,
    -5,  0,  0,  0,  0,  0,  0, -5,
    -5,  0,  0,  0,  0,  0,  0, -5,
    -5,  0,  0,  0,  0,  0,  0, -5,
    -5,  0,  0,  0,  0,  0,  0, -5,
    -5,  0,  0,  0,  0,  0,  0, -5,
     0,  0,  0,  5,  5,  0,  0,  0,
  };
  private static final int[] PST_QUEEN = {
    -20,-10,-10, -5, -5,-10,-10,-20,
    -10,  0,  0,  0,  0,  0,  0,-10,
    -10,  0,  5,  5,  5,  5,  0,-10,
     -5,  0,  5,  5,  5,  5,  0, -5,
      0,  0,  5,  5,  5,  5,  0, -5,
    -10,  5,  5,  5,  5,  5,  0,-10,
    -10,  0,  5,  0,  0,  0,  0,-10,
    -20,-10,-10, -5, -5,-10,-10,-20,
  };
  private static final int[] PST_KING_MG = {
    -30,-40,-40,-50,-50,-40,-40,-30,
    -30,-40,-40,-50,-50,-40,-40,-30,
    -30,-40,-40,-50,-50,-40,-40,-30,
    -30,-40,-40,-50,-50,-40,-40,-30,
    -20,-30,-30,-40,-40,-30,-30,-20,
    -10,-20,-20,-20,-20,-20,-20,-10,
     20, 20,  0,  0,  0,  0, 20, 20,
     20, 30, 10,  0,  0, 10, 30, 20,
  };
  private static final int[] PST_KING_EG = {
    -50,-40,-30,-20,-20,-30,-40,-50,
    -30,-20,-10,  0,  0,-10,-20,-30,
    -30,-10, 20, 30, 30, 20,-10,-30,
    -30,-10, 30, 40, 40, 30,-10,-30,
    -30,-10, 30, 40, 40, 30,-10,-30,
    -30,-10, 20, 30, 30, 20,-10,-30,
    -30,-30,  0,  0,  0,  0,-30,-30,
    -50,-30,-30,-30,-30,-30,-30,-50,
  };

  private static final int[][] PST_MG = {null, PST_PAWN_MG, PST_KNIGHT, PST_BISHOP, PST_ROOK, PST_QUEEN, PST_KING_MG};
  private static final int[][] PST_EG = {null, PST_PAWN_EG, PST_KNIGHT, PST_BISHOP, PST_ROOK, PST_QUEEN, PST_KING_EG};

  private static final int[] PASSED_BONUS = {0, 5, 10, 20, 35, 60, 100, 0}; // by rank from the pawn's own side
  private static final int[] MOBILITY_MG = {0, 0, 4, 5, 2, 1, 0};
  private static final int[] MOBILITY_EG = {0, 0, 4, 5, 4, 2, 0};

  public static final String[] TERMS = {
    "Material",
    "Piece-square tables",
    "Pawn structure",
    "Mobility",
    "King safety",
    "Bishop pair",
    "Rooks on open files",
  };

  /** Full evaluation breakdown, from White's point of view. */
  public static final class Breakdown {
    /** Final score from White's point of view. */
    public int total;
    /** 0 = pure endgame, 24 = all pieces on the board. */
    public int phase;
    /** Per-term scores for each color, indexed like {@link #TERMS}. */
    public final int[] white = new int[TERMS.length];
    public final int[] black = new int[TERMS.length];
    /** Per-square piece-square contribution (White positive), indexed rank*8+file. */
    public final int[] squares = new int[64];
  }

  private static int pstIndex(int color, int sq) {
    return color == WHITE ? (7 - sqRank(sq)) * 8 + sqFile(sq) : sqRank(sq) * 8 + sqFile(sq);
  }

  /** Score from the side-to-move's point of view (what the search needs). */
  public static int evaluate(Position pos) {
    Breakdown b = analyse(pos, false);
    return pos.side == WHITE ? b.total : -b.total;
  }

  /** Full breakdown from White's point of view (what the UI shows). */
  public static Breakdown evaluateDetailed(Position pos) {
    return analyse(pos, true);
  }

  private static Breakdown analyse(Position pos, boolean detailed) {
    int[] b = pos.board;
    int nTerms = TERMS.length;
    // mg/eg accumulators: [term][color]
    int[][] mg = new int[nTerms][2];
    int[][] eg = new int[nTerms][2];
    int[] sqMg = detailed ? new int[64] : null;
    int[] sqEg = detailed ? new int[64] : null;

    int phase = 0;
    int[] bishops = new int[2];
    // pawn files: count and the most/least advanced rank per file
    int[][] pawnCount = new int[2][8];
    int[][] pawnMinRank = {{8, 8, 8, 8, 8, 8, 8, 8}, {8, 8, 8, 8, 8, 8, 8, 8}};
    int[][] pawnMaxRank = {{-1, -1, -1, -1, -1, -1, -1, -1}, {-1, -1, -1, -1, -1, -1, -1, -1}};

    for (int sq = 0; sq < 128; sq++) {
      if ((sq & 0x88) != 0) {
        sq += 7;
        continue;
      }
      int pc = b[sq];
      if (pc == 0) continue;
      int c = colorOf(pc);
      int t = typeOf(pc);
      phase += PHASE_WEIGHT[t];
      if (t == PAWN) {
        int f = sqFile(sq);
        int r = sqRank(sq);
        pawnCount[c][f]++;
        pawnMinRank[c][f] = Math.min(pawnMinRank[c][f], r);
        pawnMaxRank[c][f] = Math.max(pawnMaxRank[c][f], r);
      }
    }

    for (int sq = 0; sq < 128; sq++) {
      if ((sq & 0x88) != 0) {
        sq += 7;
        continue;
      }
      int pc = b[sq];
      if (pc == 0) continue;
      int c = colorOf(pc);
      int them = c ^ 1;
      int t = typeOf(pc);
      int f = sqFile(sq);
      int r = sqRank(sq);

      // Material
      mg[0][c] += PIECE_VALUE[t];
      eg[0][c] += PIECE_VALUE[t];

      // Piece-square
      int idx = pstIndex(c, sq);
      mg[1][c] += PST_MG[t][idx];
      eg[1][c] += PST_EG[t][idx];
      if (detailed) {
        int sign = c == WHITE ? 1 : -1;
        sqMg[r * 8 + f] = sign * PST_MG[t][idx];
        sqEg[r * 8 + f] = sign * PST_EG[t][idx];
      }

      if (t == PAWN) {
        // Isolated: no friendly pawns on neighbouring files
        int left = f > 0 ? pawnCount[c][f - 1] : 0;
        int right = f < 7 ? pawnCount[c][f + 1] : 0;
        if (left == 0 && right == 0) {
          mg[2][c] -= 12;
          eg[2][c] -= 15;
        }
        // Passed: no enemy pawn in front on this or neighbouring files
        boolean passed = true;
        for (int df = -1; df <= 1 && passed; df++) {
          int ff = f + df;
          if (ff < 0 || ff > 7) continue;
          if (c == WHITE ? pawnMaxRank[them][ff] > r : pawnMinRank[them][ff] < r) passed = false;
        }
        if (passed) {
          int rel = c == WHITE ? r : 7 - r;
          mg[2][c] += PASSED_BONUS[rel] >> 1;
          eg[2][c] += PASSED_BONUS[rel];
        }
      } else if (t != KING) {
        // Mobility: squares this piece can move to (not blocked by own pieces)
        int n = 0;
        int[] offs = t == KNIGHT ? KNIGHT_OFFSETS : t == BISHOP ? BISHOP_OFFSETS : t == ROOK ? ROOK_OFFSETS : KING_OFFSETS;
        boolean slides = t != KNIGHT;
        for (int o : offs) {
          for (int to = sq + o; (to & 0x88) == 0; to += o) {
            int tg = b[to];
            if (tg != 0 && colorOf(tg) == c) break;
            n++;
            if (tg != 0 || !slides) break;
          }
        }
        mg[3][c] += n * MOBILITY_MG[t];
        eg[3][c] += n * MOBILITY_EG[t];
        if (t == BISHOP) bishops[c]++;
        if (t == ROOK) {
          if (pawnCount[c][f] == 0 && pawnCount[them][f] == 0) {
            mg[6][c] += 20;
            eg[6][c] += 10;
          } else if (pawnCount[c][f] == 0) {
            mg[6][c] += 10;
            eg[6][c] += 5;
          }
        }
      } else {
        // King safety (middlegame only): pawn shield and open files near the king
        int fwd = c == WHITE ? 1 : -1;
        for (int df = -1; df <= 1; df++) {
          int ff = f + df;
          if (ff < 0 || ff > 7) continue;
          for (int dr = 1; dr <= 2; dr++) {
            int rr = r + fwd * dr;
            if (rr < 0 || rr > 7) continue;
            if (b[sq88(ff, rr)] == ((c << 3) | PAWN)) {
              mg[4][c] += dr == 1 ? 12 : 6;
              break;
            }
          }
          if (pawnCount[c][ff] == 0) mg[4][c] -= 15;
        }
      }
    }

    // Doubled pawns
    for (int c = 0; c < 2; c++)
      for (int f = 0; f < 8; f++)
        if (pawnCount[c][f] > 1) {
          mg[2][c] -= 12 * (pawnCount[c][f] - 1);
          eg[2][c] -= 20 * (pawnCount[c][f] - 1);
        }

    // Bishop pair
    for (int c = 0; c < 2; c++)
      if (bishops[c] >= 2) {
        mg[5][c] += 30;
        eg[5][c] += 50;
      }

    phase = Math.min(phase, MAX_PHASE);
    Breakdown out = new Breakdown();
    out.phase = phase;
    int total = 0;
    for (int i = 0; i < nTerms; i++) {
      out.white[i] = taper(mg[i][WHITE], eg[i][WHITE], phase);
      out.black[i] = taper(mg[i][BLACK], eg[i][BLACK], phase);
      total += out.white[i] - out.black[i];
    }
    out.total = total;
    if (detailed) for (int i = 0; i < 64; i++) out.squares[i] = taper(sqMg[i], sqEg[i], phase);
    return out;
  }

  /** Blend middlegame and endgame values by phase, rounding like JavaScript's Math.round. */
  private static int taper(int m, int e, int phase) {
    return (int) Math.floor((m * phase + e * (MAX_PHASE - phase)) / (double) MAX_PHASE + 0.5);
  }
}
