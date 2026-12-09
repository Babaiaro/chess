package com.insidechess.engine;

/** Counts leaf nodes of the legal move tree to {@code depth}. The standard move-generator correctness test. */
public final class Perft {
  private Perft() {}

  public static long perft(Position pos, int depth) {
    if (depth == 0) return 1;
    long nodes = 0;
    Position.MoveList moves = pos.generate(false);
    for (int i = 0; i < moves.size; i++) {
      if (!pos.makeMove(moves.moves[i])) continue;
      nodes += depth == 1 ? 1 : perft(pos, depth - 1);
      pos.unmakeMove();
    }
    return nodes;
  }
}
