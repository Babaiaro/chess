package com.insidechess.engine;

import static com.insidechess.engine.Position.*;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * The engine's interface to the app. Everything goes in and out as plain maps, lists, strings,
 * numbers and booleans, which Flutter's platform channel codec can send to Dart as-is. Nothing here
 * depends on Android, so it can be tested on a desktop JVM.
 *
 * <p>A game is always described as a start FEN plus the UCI moves played from it, so the engine
 * sees the full history (needed for repetition detection).
 */
public final class EngineApi {

  /** Receives search updates. Called on the search thread. */
  public interface SearchListener {
    /** {@code event} has "type" = "info" or "done", the search "id", and the payload. */
    void onEvent(Map<String, Object> event);
  }

  private final Search searcher = new Search();
  private final ExecutorService thread =
      Executors.newSingleThreadExecutor(
          r -> {
            // Deep recursion in the search needs more than the default stack on Android.
            Thread t = new Thread(null, r, "chess-engine", 16L * 1024 * 1024);
            t.setDaemon(true);
            return t;
          });
  private final AtomicInteger currentId = new AtomicInteger(0);

  // ------------------------------------------------------------------ position

  /** Rebuilds the game and returns everything the UI needs to draw it. Throws on a bad FEN. */
  public static Map<String, Object> describe(String startFen, List<String> moves) {
    Position start = Position.fromFen(startFen);
    Position pos = Position.fromFen(startFen);
    List<String> san = new ArrayList<>();
    for (String u : moves) {
      int m = pos.parseUci(u);
      if (m == 0) throw new IllegalArgumentException("Illegal move " + u);
      san.add(pos.toSan(m));
      pos.makeMove(m);
    }

    Map<String, Object> out = new HashMap<>();
    List<Integer> board = new ArrayList<>(64);
    for (int i = 0; i < 64; i++) board.add(pos.board[sq88(i % 8, i / 8)]);
    out.put("board", board);
    out.put("side", pos.side);
    out.put("fen", pos.toFen());
    out.put("fullmove", pos.fullmove);
    out.put("startSide", start.side);
    out.put("startFullmove", start.fullmove);
    out.put("san", san);
    boolean inCheck = pos.inCheck();
    out.put("inCheck", inCheck);
    out.put("checkSquare", inCheck ? toIndex(pos.kings[pos.side]) : -1);

    Position.MoveList legal = pos.legalMoves();
    List<String> legalUci = new ArrayList<>(legal.size);
    for (int i = 0; i < legal.size; i++) legalUci.add(moveToUci(legal.moves[i]));
    out.put("legal", legalUci);

    String status = "";
    if (legal.size == 0) status = inCheck ? "Checkmate: " + (pos.side == WHITE ? "Black" : "White") + " wins" : "Stalemate: draw";
    else if (pos.halfmove >= 100) status = "Draw by the 50-move rule";
    else if (pos.repetitionCount() >= 3) status = "Draw by threefold repetition";
    else if (pos.insufficientMaterial()) status = "Draw: insufficient material";
    out.put("status", status);

    Evaluate.Breakdown ev = Evaluate.evaluateDetailed(pos);
    Map<String, Object> evalMap = new HashMap<>();
    evalMap.put("total", ev.total);
    evalMap.put("phase", ev.phase);
    List<Map<String, Object>> terms = new ArrayList<>();
    for (int i = 0; i < Evaluate.TERMS.length; i++) {
      Map<String, Object> t = new HashMap<>();
      t.put("name", Evaluate.TERMS[i]);
      t.put("white", ev.white[i]);
      t.put("black", ev.black[i]);
      terms.add(t);
    }
    evalMap.put("terms", terms);
    List<Integer> squares = new ArrayList<>(64);
    for (int v : ev.squares) squares.add(v);
    evalMap.put("squares", squares);
    out.put("eval", evalMap);

    // White attackers minus Black attackers, per square
    List<Integer> control = new ArrayList<>(64);
    for (int i = 0; i < 64; i++) {
      int sq = sq88(i % 8, i / 8);
      control.add(pos.countAttackers(sq, WHITE) - pos.countAttackers(sq, BLACK));
    }
    out.put("control", control);
    return out;
  }

  /** Returns null if the FEN is valid, otherwise a human-readable reason. */
  public static String validateFen(String fen) {
    try {
      Position.fromFen(fen);
      return null;
    } catch (RuntimeException e) {
      return e.getMessage();
    }
  }

  /** Board index used by the UI: rank * 8 + file. */
  private static int toIndex(int sq) {
    return sqRank(sq) * 8 + sqFile(sq);
  }

  private static Position replay(String fen, List<String> moves) {
    Position pos = Position.fromFen(fen);
    for (String u : moves) {
      int m = pos.parseUci(u);
      if (m == 0) break;
      pos.makeMove(m);
    }
    return pos;
  }

  // --------------------------------------------------------------------- trace

  public static Map<String, Object> trace(String fen, List<String> moves, int depth) {
    Position pos = replay(fen, moves);
    Trace.Result r = Trace.trace(pos, depth);
    Map<String, Object> out = new HashMap<>();
    out.put("children", nodesToWire(r.children));
    out.put("nodes", r.nodes);
    out.put("truncated", r.truncated);
    out.put("bestSan", r.bestSan);
    out.put("score", r.score);
    return out;
  }

  private static List<Map<String, Object>> nodesToWire(List<Trace.Node> nodes) {
    List<Map<String, Object>> out = new ArrayList<>(nodes.size());
    for (Trace.Node n : nodes) {
      Map<String, Object> m = new HashMap<>();
      m.put("id", n.id);
      m.put("san", n.san);
      m.put("value", n.value);
      m.put("alpha", n.alpha);
      m.put("beta", n.beta);
      m.put("outcome", n.outcome.label);
      m.put("skipped", n.skipped);
      m.put("leaf", n.leaf);
      m.put("children", nodesToWire(n.children));
      out.add(m);
    }
    return out;
  }

  // -------------------------------------------------------------------- search

  /**
   * Starts a search on the engine thread, stopping any search already running. Updates for this
   * search carry {@code id}; once a newer search starts or {@link #stop} is called, events of older
   * searches are dropped.
   */
  public void startSearch(int id, String fen, List<String> moves, int maxDepth, long timeMs, int multiPV,
      SearchListener listener) {
    currentId.set(id);
    thread.execute(
        () -> {
          if (currentId.get() != id) return; // superseded before it began
          Position pos = replay(fen, moves);
          Position root = pos.copy();
          Search.Options opts = new Search.Options(maxDepth, timeMs, multiPV);
          opts.shouldStop = () -> currentId.get() != id;
          opts.onInfo =
              info -> {
                if (currentId.get() != id) return;
                Map<String, Object> ev = new HashMap<>();
                ev.put("type", "info");
                ev.put("id", id);
                ev.put("info", infoToWire(root, info));
                listener.onEvent(ev);
              };
          Search.Result result;
          try {
            result = searcher.search(pos, opts);
          } catch (RuntimeException e) {
            result = null;
          }
          if (currentId.get() != id) return;
          Map<String, Object> done = new HashMap<>();
          done.put("type", "done");
          done.put("id", id);
          done.put("bestMove", result != null && result.bestMove != 0 ? moveToUci(result.bestMove) : null);
          done.put("info", result != null && result.info != null ? infoToWire(root, result.info) : null);
          listener.onEvent(done);
        });
  }

  /** Stops the current search. Its result is discarded. */
  public void stop() {
    currentId.incrementAndGet();
  }

  /** Forgets the transposition table and move-ordering history (for a new game). */
  public void clear() {
    stop();
    thread.execute(searcher::clear);
  }

  public void shutdown() {
    stop();
    thread.shutdownNow();
  }

  private static Map<String, Object> infoToWire(Position root, Search.Info info) {
    Map<String, Object> out = new HashMap<>();
    out.put("depth", info.depth);
    out.put("seldepth", info.seldepth);
    out.put("timeMs", info.timeMs);
    out.put("nps", info.nps);
    List<Map<String, Object>> lines = new ArrayList<>();
    for (Search.Line l : info.lines) {
      Map<String, Object> m = new HashMap<>();
      m.put("score", l.score);
      m.put("mate", l.mate);
      List<String> pv = new ArrayList<>();
      for (int mv : l.pv) pv.add(moveToUci(mv));
      m.put("pv", pv);
      m.put("san", Search.pvToSan(root, l.pv));
      lines.add(m);
    }
    out.put("lines", lines);
    Search.Stats s = info.stats;
    Map<String, Object> stats = new LinkedHashMap<>();
    stats.put("nodes", s.nodes);
    stats.put("qnodes", s.qnodes);
    stats.put("ttProbes", s.ttProbes);
    stats.put("ttHits", s.ttHits);
    stats.put("ttCutoffs", s.ttCutoffs);
    stats.put("betaCutoffs", s.betaCutoffs);
    stats.put("firstMoveCutoffs", s.firstMoveCutoffs);
    stats.put("nullCutoffs", s.nullCutoffs);
    stats.put("lmrReductions", s.lmrReductions);
    stats.put("lmrResearches", s.lmrResearches);
    stats.put("pvsResearches", s.pvsResearches);
    out.put("stats", stats);
    return out;
  }
}
