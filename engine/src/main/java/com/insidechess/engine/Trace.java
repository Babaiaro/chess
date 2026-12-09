package com.insidechess.engine;

import static com.insidechess.engine.Position.*;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.List;

/**
 * A small, fully recorded alpha-beta search for the "Search tree" view.
 *
 * <p>The real engine ({@link Search}) is far too fast and large to show node by node, so this runs
 * plain alpha-beta (captures ordered first, no TT, no pruning tricks, static evaluation at the
 * leaves) and keeps every node. It shows the core idea: once a move is good enough to "refute" the
 * opponent's choice, the remaining siblings are skipped (a beta cutoff).
 */
public final class Trace {
  private Trace() {}

  /** Stands in for infinity in the [alpha, beta] window. Larger than any real score. */
  public static final int INFINITE = Search.INF;

  public enum Outcome {
    NEW_BEST("new best"),
    CUTOFF("cutoff"),
    NOT_BETTER("not better"),
    UNEXPLORED("unexplored");

    public final String label;

    Outcome(String label) {
      this.label = label;
    }
  }

  public static final class Node {
    public int id;
    public String san;
    /** Value of this move for the player who played it (higher = better for them); null if unexplored. */
    public Integer value;
    /** The window [alpha, beta] of the parent when this move was tried, from the mover's view. */
    public int alpha;

    public int beta;
    public Outcome outcome = Outcome.NOT_BETTER;
    /** Number of sibling moves skipped because this move caused a cutoff. */
    public int skipped;

    public boolean leaf;
    public List<Node> children = new ArrayList<>();
  }

  public static final class Result {
    public List<Node> children;
    public int nodes;
    public boolean truncated;
    public String bestSan;
    public int score;
  }

  public static Result trace(Position pos, int depth) {
    return trace(pos, depth, 6000);
  }

  public static Result trace(Position pos, int depth, int maxNodes) {
    Tracer t = new Tracer(pos, maxNodes);
    List<Node> children = new ArrayList<>();
    int score = t.ab(depth, -INFINITE, INFINITE, 0, children);
    Result r = new Result();
    r.children = children;
    r.nodes = t.nodes;
    r.truncated = t.truncated;
    r.score = score;
    r.bestSan = "";
    for (Node c : children) if (c.outcome == Outcome.NEW_BEST) r.bestSan = c.san;
    return r;
  }

  private static final class Tracer {
    final Position pos;
    final int maxNodes;
    int nodes = 0;
    boolean truncated = false;
    int nextId = 0;

    Tracer(Position pos, int maxNodes) {
      this.pos = pos;
      this.maxNodes = maxNodes;
    }

    int victimValue(int m) {
      int victim = (moveFlags(m) & FLAG_EP) != 0 ? PAWN : typeOf(pos.board[moveTo(m)]);
      return Evaluate.PIECE_VALUE[victim] + Evaluate.PIECE_VALUE[movePromo(m)];
    }

    /** Returns the score from the side-to-move's view and fills {@code kids} with the recorded moves. */
    int ab(int depthLeft, int alpha, int beta, int ply, List<Node> kids) {
      nodes++;
      if (depthLeft == 0 || nodes >= maxNodes) {
        if (depthLeft > 0) truncated = true;
        return Evaluate.evaluate(pos);
      }
      Position.MoveList legalList = pos.legalMoves();
      if (legalList.size == 0) return pos.inCheck() ? -Search.MATE + ply : 0;

      // order captures first (most valuable victim); the sort is stable like JavaScript's
      Integer[] legal = legalList.toList().toArray(new Integer[0]);
      Arrays.sort(legal, Comparator.comparingInt((Integer m) -> -victimValue(m)));
      String[] sans = new String[legal.length];
      for (int i = 0; i < legal.length; i++) sans[i] = pos.toSan(legal[i], legalList);

      int best = Integer.MIN_VALUE;
      for (int i = 0; i < legal.length; i++) {
        int a0 = alpha;
        pos.makeMove(legal[i]);
        List<Node> grand = new ArrayList<>();
        int childScore = ab(depthLeft - 1, -beta, -alpha, ply + 1, grand);
        pos.unmakeMove();
        int value = -childScore;
        Node node = new Node();
        node.id = nextId++;
        node.san = sans[i];
        node.value = value;
        node.alpha = a0;
        node.beta = beta;
        node.leaf = depthLeft == 1 || grand.isEmpty();
        node.children = grand;
        kids.add(node);
        if (value > best) best = value;
        if (value > alpha) {
          alpha = value;
          node.outcome = Outcome.NEW_BEST;
        }
        if (alpha >= beta) {
          node.outcome = Outcome.CUTOFF;
          node.skipped = legal.length - i - 1;
          for (int j = i + 1; j < legal.length; j++) {
            Node u = new Node();
            u.id = nextId++;
            u.san = sans[j];
            u.value = null;
            u.alpha = alpha;
            u.beta = beta;
            u.outcome = Outcome.UNEXPLORED;
            u.leaf = true;
            kids.add(u);
          }
          break;
        }
      }
      return best;
    }
  }
}
