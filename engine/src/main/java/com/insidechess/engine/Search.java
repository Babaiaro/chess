package com.insidechess.engine;

import static com.insidechess.engine.Position.*;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * Search: "which move is best, looking ahead?"
 *
 * <ul>
 *   <li>Negamax alpha-beta: explores the move tree, skipping branches that can't change the result.
 *   <li>Iterative deepening: search depth 1, then 2, then 3... Each finished depth gives a usable
 *       answer and improves move ordering for the next.
 *   <li>Principal variation search (PVS): after the first move, try to prove the others are worse
 *       with a cheap "null window" search; re-search only if one surprises us.
 *   <li>Transposition table (TT): remembers positions already searched (keyed by Zobrist hash),
 *       since the same position is reached by different move orders.
 *   <li>Move ordering: TT move, then captures (most valuable victim / least valuable attacker),
 *       then killer moves, then history heuristic.
 *   <li>Null-move pruning: "if I pass and I'm still winning, this node is too good for the opponent
 *       to allow" — prune it.
 *   <li>Late move reductions (LMR): quiet moves sorted late are searched one ply shallower first.
 *   <li>Quiescence search: at the horizon, keep searching captures so we never evaluate in the
 *       middle of an exchange.
 * </ul>
 */
public final class Search {
  public static final int MATE = 100000;
  public static final int INF = 1000000;
  private static final int MAX_PLY = 128;
  private static final int TT_BITS = 20;
  private static final int TT_SIZE = 1 << TT_BITS;
  private static final int TT_MASK = TT_SIZE - 1;
  private static final byte TT_EXACT = 1;
  private static final byte TT_LOWER = 2; // score is at least this (beta cutoff)
  private static final byte TT_UPPER = 3; // score is at most this (no move beat alpha)

  public static final class Stats {
    public long nodes, qnodes, ttProbes, ttHits, ttCutoffs, betaCutoffs, firstMoveCutoffs;
    public long nullCutoffs, lmrReductions, lmrResearches, pvsResearches;

    Stats copy() {
      Stats s = new Stats();
      s.nodes = nodes;
      s.qnodes = qnodes;
      s.ttProbes = ttProbes;
      s.ttHits = ttHits;
      s.ttCutoffs = ttCutoffs;
      s.betaCutoffs = betaCutoffs;
      s.firstMoveCutoffs = firstMoveCutoffs;
      s.nullCutoffs = nullCutoffs;
      s.lmrReductions = lmrReductions;
      s.lmrResearches = lmrResearches;
      s.pvsResearches = pvsResearches;
      return s;
    }
  }

  public static final class Line {
    /** Centipawns from the side-to-move's view. */
    public final int score;
    /** Moves to mate (positive = side to move mates), or null. */
    public final Integer mate;

    public final int[] pv;

    Line(int score, int[] pv) {
      this.score = score;
      this.mate = mateIn(score);
      this.pv = pv;
    }
  }

  public static final class Info {
    public int depth;
    public int seldepth;
    public long timeMs;
    public long nps;
    public List<Line> lines;
    public Stats stats;
  }

  public interface InfoListener {
    void onInfo(Info info);
  }

  /** Polled during the search; returning true stops it. */
  public interface StopCheck {
    boolean shouldStop();
  }

  public static final class Options {
    public int maxDepth = 20;
    public long timeMs = 2000;
    public int multiPV = 1;
    public InfoListener onInfo;
    /** Polled during the search; returning true stops it (it still returns the best move so far). */
    public StopCheck shouldStop;

    public Options(int maxDepth, long timeMs, int multiPV) {
      this.maxDepth = maxDepth;
      this.timeMs = timeMs;
      this.multiPV = multiPV;
    }
  }

  public static final class Result {
    public final int bestMove;
    public final Info info;

    Result(int bestMove, Info info) {
      this.bestMove = bestMove;
      this.info = info;
    }
  }

  public static Integer mateIn(int score) {
    if (score > MATE - MAX_PLY) return (int) Math.ceil((MATE - score) / 2.0);
    if (score < -MATE + MAX_PLY) return -(int) Math.ceil((MATE + score) / 2.0);
    return null;
  }

  // Transposition table, struct-of-arrays
  private final long[] ttKey = new long[TT_SIZE];
  private final int[] ttMove = new int[TT_SIZE];
  private final int[] ttScore = new int[TT_SIZE];
  private final byte[] ttDepth = new byte[TT_SIZE];
  private final byte[] ttFlag = new byte[TT_SIZE];

  private final int[] killers = new int[MAX_PLY * 2];
  private final int[] history = new int[16 * 128];
  private final int[] pvTable = new int[MAX_PLY * MAX_PLY];
  private final int[] pvLen = new int[MAX_PLY];

  private Stats stats = new Stats();
  private int seldepth = 0;
  private long deadline = 0;
  private boolean stopped = false;
  private StopCheck shouldStop;

  private final Position.MoveList excluded = new Position.MoveList();

  public void clear() {
    Arrays.fill(ttFlag, (byte) 0);
    Arrays.fill(history, 0);
    Arrays.fill(killers, 0);
  }

  private static long nowMs() {
    return System.nanoTime() / 1_000_000L;
  }

  public Result search(Position pos, Options opts) {
    long start = nowMs();
    deadline = start + opts.timeMs;
    stopped = false;
    shouldStop = opts.shouldStop;
    stats = new Stats();
    Arrays.fill(killers, 0);
    for (int i = 0; i < history.length; i++) history[i] >>= 2; // age history

    Position.MoveList rootMoves = pos.legalMoves();
    if (rootMoves.size == 0) return new Result(0, null);
    int multiPV = Math.max(1, Math.min(opts.multiPV, rootMoves.size));

    Result best = new Result(rootMoves.get(0), null);

    for (int depth = 1; depth <= opts.maxDepth; depth++) {
      seldepth = 0;
      List<Line> lines = new ArrayList<>();
      excluded.size = 0;
      for (int k = 0; k < multiPV; k++) {
        int score = negamax(pos, depth, -INF, INF, 0, true);
        if (stopped) break;
        int[] pv = Arrays.copyOf(pvTable, pvLen[0]);
        if (pv.length == 0) break;
        lines.add(new Line(score, pv));
        excluded.add(pv[0]);
      }
      excluded.size = 0;
      if (lines.isEmpty()) break; // aborted before finishing even the main line
      if (stopped && lines.size() < multiPV) {
        // Partial depth: the main line is still trustworthy, keep it.
        best = new Result(lines.get(0).pv[0], best.info);
        break;
      }
      lines.sort((a, b) -> Integer.compare(b.score, a.score));
      long timeMs = nowMs() - start;
      Info info = new Info();
      info.depth = depth;
      info.seldepth = seldepth;
      info.timeMs = timeMs;
      info.nps = Math.round(stats.nodes / (double) Math.max(timeMs, 1) * 1000);
      info.lines = lines;
      info.stats = stats.copy();
      best = new Result(lines.get(0).pv[0], info);
      if (opts.onInfo != null) opts.onInfo.onInfo(info);

      Integer m = lines.get(0).mate;
      if (m != null && depth >= Math.abs(m) * 2 + 1) break; // forced mate found and confirmed
      if (rootMoves.size == 1 && depth >= 4) break; // only one legal move
      if (shouldStop != null && shouldStop.shouldStop()) break;
      if (nowMs() - start > opts.timeMs * 0.55) break; // next depth won't finish
    }
    return best;
  }

  private void checkTime() {
    if ((stats.nodes & 1023) == 0 && (nowMs() > deadline || (shouldStop != null && shouldStop.shouldStop()))) stopped = true;
  }

  private int[] scoreMoves(Position pos, Position.MoveList moves, int ttMv, int ply) {
    int[] b = pos.board;
    int[] scores = new int[moves.size];
    for (int i = 0; i < moves.size; i++) {
      int m = moves.moves[i];
      if (m == ttMv) {
        scores[i] = 2_000_000;
        continue;
      }
      int victim = (moveFlags(m) & FLAG_EP) != 0 ? PAWN : typeOf(b[moveTo(m)]);
      int promo = movePromo(m);
      if (victim != 0 || promo != 0) {
        // MVV-LVA: take the biggest piece with the smallest attacker first
        scores[i] = 1_000_000 + Evaluate.PIECE_VALUE[victim] * 10 + Evaluate.PIECE_VALUE[promo] - typeOf(b[moveFrom(m)]);
      } else if (m == killers[ply * 2]) scores[i] = 900_000;
      else if (m == killers[ply * 2 + 1]) scores[i] = 800_000;
      else scores[i] = history[b[moveFrom(m)] * 128 + moveTo(m)];
    }
    return scores;
  }

  /** Selection sort step: bring the best-scored remaining move to index i. */
  private static void pick(Position.MoveList moves, int[] scores, int i) {
    int bi = i;
    for (int j = i + 1; j < moves.size; j++) if (scores[j] > scores[bi]) bi = j;
    if (bi != i) {
      int tm = moves.moves[i];
      moves.moves[i] = moves.moves[bi];
      moves.moves[bi] = tm;
      int ts = scores[i];
      scores[i] = scores[bi];
      scores[bi] = ts;
    }
  }

  private void updatePv(int ply, int m) {
    int base = ply * MAX_PLY;
    int child = (ply + 1) * MAX_PLY;
    pvTable[base] = m;
    int n = pvLen[ply + 1];
    System.arraycopy(pvTable, child, pvTable, base + 1, n);
    pvLen[ply] = n + 1;
  }

  private int negamax(Position pos, int depth, int alpha, int beta, int ply, boolean allowNull) {
    pvLen[ply] = 0;
    checkTime();
    if (stopped) return 0;

    if (ply > 0) {
      if (pos.halfmove >= 100 || pos.isRepetition() || pos.insufficientMaterial()) return 0;
      if (ply >= MAX_PLY - 1) return Evaluate.evaluate(pos);
    }

    boolean inCheck = pos.inCheck();
    if (inCheck) depth++; // check extension: never stop searching while in check
    if (depth <= 0) return quiesce(pos, alpha, beta, ply);

    stats.nodes++;
    boolean isPv = beta - alpha > 1;

    // ---- Transposition table probe
    int idx = (int) (pos.hash & TT_MASK);
    int ttMv = 0;
    stats.ttProbes++;
    if (ttFlag[idx] != 0 && ttKey[idx] == pos.hash) {
      stats.ttHits++;
      ttMv = ttMove[idx];
      if (ply > 0 && !isPv && ttDepth[idx] >= depth) {
        int s = ttScore[idx];
        if (s > MATE - MAX_PLY) s -= ply;
        else if (s < -MATE + MAX_PLY) s += ply;
        byte f = ttFlag[idx];
        if (f == TT_EXACT || (f == TT_LOWER && s >= beta) || (f == TT_UPPER && s <= alpha)) {
          stats.ttCutoffs++;
          return s;
        }
      }
    }

    // ---- Null-move pruning
    if (allowNull && !isPv && !inCheck && ply > 0 && depth >= 3 && pos.hasNonPawnMaterial(pos.side)
        && Evaluate.evaluate(pos) >= beta) {
      int r = depth > 6 ? 3 : 2;
      pos.makeNull();
      int s = -negamax(pos, depth - 1 - r, -beta, -beta + 1, ply + 1, false);
      pos.unmakeNull();
      if (stopped) return 0;
      if (s >= beta) {
        stats.nullCutoffs++;
        return beta;
      }
    }

    Position.MoveList moves = pos.generate(false);
    int[] scores = scoreMoves(pos, moves, ttMv, ply);
    int alphaOrig = alpha;
    int bestScore = -INF;
    int bestMove = 0;
    int legal = 0;

    for (int i = 0; i < moves.size; i++) {
      pick(moves, scores, i);
      int m = moves.moves[i];
      if (ply == 0 && excluded.contains(m)) continue;
      boolean quiet = pos.board[moveTo(m)] == 0 && movePromo(m) == 0 && (moveFlags(m) & FLAG_EP) == 0;
      if (!pos.makeMove(m)) continue;
      legal++;

      int score;
      if (legal == 1) {
        score = -negamax(pos, depth - 1, -beta, -alpha, ply + 1, true);
      } else {
        // Late move reduction for quiet moves ordered late
        int reduction = 0;
        if (quiet && !inCheck && depth >= 3 && legal > 4 && scores[i] < 800_000) {
          reduction = legal > 10 ? 2 : 1;
          stats.lmrReductions++;
        }
        score = -negamax(pos, depth - 1 - reduction, -alpha - 1, -alpha, ply + 1, true);
        if (reduction > 0 && score > alpha && !stopped) {
          stats.lmrResearches++;
          score = -negamax(pos, depth - 1, -alpha - 1, -alpha, ply + 1, true);
        }
        if (score > alpha && score < beta && !stopped) {
          stats.pvsResearches++;
          score = -negamax(pos, depth - 1, -beta, -alpha, ply + 1, true);
        }
      }
      pos.unmakeMove();
      if (stopped) return 0;

      if (score > bestScore) {
        bestScore = score;
        bestMove = m;
        if (score > alpha) {
          alpha = score;
          updatePv(ply, m);

          if (score >= beta) {
            stats.betaCutoffs++;
            if (legal == 1) stats.firstMoveCutoffs++;
            if (quiet) {
              if (killers[ply * 2] != m) {
                killers[ply * 2 + 1] = killers[ply * 2];
                killers[ply * 2] = m;
              }
              history[pos.board[moveFrom(m)] * 128 + moveTo(m)] += depth * depth;
            }
            break;
          }
        }
      }
    }

    if (legal == 0) {
      if (ply == 0 && excluded.size > 0) return -INF; // all moves excluded (multi-PV)
      return inCheck ? -MATE + ply : 0; // checkmate or stalemate
    }

    if (!(ply == 0 && excluded.size > 0)) {
      int s = bestScore;
      if (s > MATE - MAX_PLY) s += ply;
      else if (s < -MATE + MAX_PLY) s -= ply;
      ttKey[idx] = pos.hash;
      ttMove[idx] = bestMove;
      ttScore[idx] = s;
      ttDepth[idx] = (byte) Math.min(depth, 127);
      ttFlag[idx] = bestScore >= beta ? TT_LOWER : bestScore > alphaOrig ? TT_EXACT : TT_UPPER;
    }
    return bestScore;
  }

  private int quiesce(Position pos, int alpha, int beta, int ply) {
    pvLen[ply] = 0;
    stats.nodes++;
    stats.qnodes++;
    if (ply > seldepth) seldepth = ply;
    checkTime();
    if (stopped) return 0;

    int standPat = Evaluate.evaluate(pos);
    if (ply >= MAX_PLY - 1) return standPat;
    if (standPat >= beta) return standPat;
    if (standPat > alpha) alpha = standPat;

    Position.MoveList moves = pos.generate(true);
    int[] scores = scoreMoves(pos, moves, 0, ply);
    int best = standPat;
    for (int i = 0; i < moves.size; i++) {
      pick(moves, scores, i);
      int m = moves.moves[i];
      // Delta pruning: even winning this piece can't lift us to alpha
      int victim = (moveFlags(m) & FLAG_EP) != 0 ? PAWN : typeOf(pos.board[moveTo(m)]);
      if (movePromo(m) == 0 && standPat + Evaluate.PIECE_VALUE[victim] + 200 < alpha) continue;
      if (!pos.makeMove(m)) continue;
      int score = -quiesce(pos, -beta, -alpha, ply + 1);
      pos.unmakeMove();
      if (stopped) return 0;
      if (score > best) {
        best = score;
        if (score > alpha) {
          alpha = score;
          updatePv(ply, m);
          if (score >= beta) break;
        }
      }
    }
    return best;
  }

  /** Convert a PV of encoded moves to SAN, playing them on a copy of the position. */
  public static List<String> pvToSan(Position pos, int[] pv) {
    Position p = pos.copy();
    List<String> out = new ArrayList<>();
    for (int m : pv) {
      Position.MoveList legal = p.legalMoves();
      if (!legal.contains(m)) break;
      out.add(p.toSan(m, legal));
      p.makeMove(m);
    }
    return out;
  }
}
