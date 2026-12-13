package com.insidechess.engine;

import static com.insidechess.engine.Position.*;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Engine tests. Self-contained (no test framework needed): run {@code ./test.sh} in this
 * directory's engine root, or {@code java} this class with the engine on the classpath.
 */
public final class EngineTests {
  private static int passed = 0;
  private static final List<String> failures = new ArrayList<>();

  interface Body {
    void run() throws Exception;
  }

  static void test(String name, Body body) {
    long t0 = System.nanoTime();
    try {
      body.run();
      passed++;
      System.out.printf("  ok    %s (%d ms)%n", name, (System.nanoTime() - t0) / 1_000_000);
    } catch (Throwable e) {
      failures.add(name + ": " + e);
      System.out.printf("  FAIL  %s: %s%n", name, e);
    }
  }

  static void check(boolean cond, String msg) {
    if (!cond) throw new AssertionError(msg);
  }

  static void eq(Object expected, Object actual) {
    if (expected == null ? actual != null : !expected.equals(actual))
      throw new AssertionError("expected " + expected + " but got " + actual);
  }

  static Search.Result best(String fen, int depth) {
    return new Search().search(Position.fromFen(fen), new Search.Options(depth, 5000, 1));
  }

  static List<String> sans(Position p) {
    List<String> out = new ArrayList<>();
    Position.MoveList legal = p.legalMoves();
    for (int i = 0; i < legal.size; i++) out.add(p.toSan(legal.get(i)));
    return out;
  }

  public static void main(String[] args) throws Exception {
    // Reference counts from the Chess Programming Wiki "Perft Results" page.
    Object[][] perft = {
      {"start position", START_FEN, new long[] {20, 400, 8902, 197281}},
      {"kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", new long[] {48, 2039, 97862}},
      {"position 3", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", new long[] {14, 191, 2812, 43238}},
      {"position 4", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", new long[] {6, 264, 9467}},
      {"position 5", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", new long[] {44, 1486, 62379}},
    };
    System.out.println("perft");
    for (Object[] c : perft) {
      String name = (String) c[0];
      String fen = (String) c[1];
      long[] counts = (long[]) c[2];
      for (int i = 0; i < counts.length; i++) {
        int depth = i + 1;
        long expected = counts[i];
        test(name + " depth " + depth + " = " + expected, () -> {
          Position pos = Position.fromFen(fen);
          long before = pos.hash;
          eq(expected, Perft.perft(pos, depth));
          eq(Position.fromFen(fen).toFen(), pos.toFen()); // make/unmake restored the position
          eq(before, pos.hash);
        });
      }
    }

    System.out.println("evaluation");
    test("start position is balanced", () -> eq(0, Evaluate.evaluateDetailed(Position.fromFen(START_FEN)).total));
    test("is symmetric (mirror position gives same score for side to move)", () -> {
      Position a = Position.fromFen("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3");
      Position b = Position.fromFen("rnbqkb1r/pppp1ppp/5n2/4p3/4P3/2N5/PPPP1PPP/R1BQKBNR b KQkq - 2 3");
      eq(Evaluate.evaluate(a), Evaluate.evaluate(b));
    });
    test("terms add up to the total", () -> {
      Evaluate.Breakdown e = Evaluate.evaluateDetailed(
          Position.fromFen("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"));
      int sum = 0;
      for (int i = 0; i < Evaluate.TERMS.length; i++) sum += e.white[i] - e.black[i];
      eq(e.total, sum);
    });

    System.out.println("search");
    test("finds mate in 1 (back rank)", () -> {
      Search.Result r = best("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", 6);
      eq("a1a8", moveToUci(r.bestMove));
      eq(1, r.info.lines.get(0).mate);
    });
    test("finds mate in 2", () -> {
      // Two-rook ladder: 1. Ra7 (cuts off the 7th rank) ... 2. Rb8#
      eq(2, best("7k/8/8/8/8/8/R7/1R4K1 w - - 0 1", 6).info.lines.get(0).mate);
    });
    test("wins a hanging queen", () ->
        eq("c1g5", moveToUci(best("rnb1kbnr/pppp1ppp/8/4p1q1/4P3/3P4/PPP2PPP/RNBQKBNR w KQkq - 1 3", 6).bestMove)));
    test("avoids stalemating when winning", () -> {
      int score = best("7k/8/6Q1/8/8/8/8/6K1 w - - 0 1", 4).info.lines.get(0).score;
      check(score > 500, "score " + score + " should be > 500");
    });
    test("reports multiple lines with multi-PV", () -> {
      Position pos = Position.fromFen(START_FEN);
      Search.Result r = new Search().search(pos, new Search.Options(3, 5000, 3));
      eq(3, r.info.lines.size());
      Set<Integer> first = new HashSet<>();
      for (Search.Line l : r.info.lines) first.add(l.pv[0]);
      eq(3, first.size());
      eq(START_FEN, pos.toFen());
    });
    test("stops when asked", () -> {
      long t0 = System.nanoTime();
      Search.Options o = new Search.Options(30, 60_000, 1);
      o.shouldStop = () -> System.nanoTime() - t0 > 200_000_000L;
      Search.Result r = new Search().search(Position.fromFen(START_FEN), o);
      check(r.bestMove != 0, "should still return a move");
      check(System.nanoTime() - t0 < 2_000_000_000L, "took too long to stop");
    });

    System.out.println("notation");
    test("produces SAN with disambiguation, castling and checks", () -> {
      List<String> s = sans(Position.fromFen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"));
      check(s.contains("O-O"), "O-O in " + s);
      check(s.contains("O-O-O"), "O-O-O in " + s);
      check(s.contains("Rxa8+"), "Rxa8+ in " + s);
      List<String> s2 = sans(Position.fromFen("6k1/8/8/8/8/8/4K3/R6R w - - 0 1"));
      check(s2.contains("Rad1"), "Rad1 in " + s2);
      check(s2.contains("Rhd1"), "Rhd1 in " + s2);
    });
    test("rejects bad FEN", () -> {
      check(EngineApi.validateFen("8/8/8/8/8/8/8/8 w - - 0 1") != null, "no kings should be rejected");
      eq(null, EngineApi.validateFen(START_FEN));
    });

    System.out.println("trace");
    test("records cutoffs and agrees on a capture", () -> {
      Trace.Result t = Trace.trace(Position.fromFen("rnb1kbnr/pppp1ppp/8/4p1q1/4P3/3P4/PPP2PPP/RNBQKBNR w KQkq - 1 3"), 2);
      eq("Bxg5", t.bestSan);
      boolean cutoff = false;
      for (Trace.Node c : t.children) for (Trace.Node g : c.children) if (g.outcome == Trace.Outcome.CUTOFF) cutoff = true;
      check(cutoff, "expected a cutoff at ply 2");
    });

    System.out.println("app bridge");
    test("describe() reports moves, status and evaluation", () -> {
      Map<String, Object> d = EngineApi.describe(START_FEN, List.of("f2f3", "e7e5", "g2g4", "d8h4"));
      eq(List.of("f3", "e5", "g4", "Qh4#"), d.get("san"));
      eq("Checkmate: Black wins", d.get("status"));
      eq(true, d.get("inCheck"));
      eq(4, d.get("checkSquare")); // e1
      eq(64, ((List<?>) d.get("board")).size());
      check(((List<?>) d.get("legal")).isEmpty(), "no legal moves after mate");
    });
    test("search streams info then done", () -> {
      EngineApi api = new EngineApi();
      CountDownLatch done = new CountDownLatch(1);
      AtomicReference<Object> bestMove = new AtomicReference<>();
      List<String> types = new ArrayList<>();
      api.startSearch(7, "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", List.of(), 6, 3000, 2, ev -> {
        synchronized (types) {
          types.add((String) ev.get("type"));
        }
        if ("done".equals(ev.get("type"))) {
          bestMove.set(ev.get("bestMove"));
          done.countDown();
        }
      });
      check(done.await(10, TimeUnit.SECONDS), "search did not finish");
      eq("a1a8", bestMove.get());
      check(types.get(0).equals("info"), "first event should be info: " + types);
      api.shutdown();
    });
    test("stop() drops the result of the running search", () -> {
      EngineApi api = new EngineApi();
      List<Object> events = new ArrayList<>();
      api.startSearch(1, START_FEN, List.of(), 30, 60_000, 1, ev -> {
        synchronized (events) {
          events.add(ev.get("type"));
        }
      });
      Thread.sleep(300);
      api.stop();
      int n;
      synchronized (events) {
        n = events.size();
      }
      CountDownLatch done = new CountDownLatch(1);
      long t0 = System.nanoTime();
      api.startSearch(2, START_FEN, List.of("e2e4"), 3, 2000, 1, ev -> {
        if ("done".equals(ev.get("type"))) done.countDown();
      });
      check(done.await(5, TimeUnit.SECONDS), "next search should start promptly");
      check(System.nanoTime() - t0 < 3_000_000_000L, "stopped search kept running");
      synchronized (events) {
        eq(n, events.size());
      }
      api.shutdown();
    });

    // ---- Learn tabs (app/assets/learn.json; test.sh runs from engine/)
    java.nio.file.Path learn = java.nio.file.Paths.get("../app/assets/learn.json");
    test("learn: four tabs in order", () ->
        eq(List.of("Openings", "Defenses", "Tactics", "Strategy & Endgame"), LessonCheck.tabs(learn)));
    for (LessonCheck.Lesson l : LessonCheck.load(learn)) {
      test("learn: " + l.name + " is legal", () -> {
        Position p = Position.fromFen(l.fen);
        check(p.legalMoves().size > 0, "no legal moves in the start position");
        for (String u : l.moves) {
          int m = p.parseUci(u);
          check(m != 0, u + " is not legal");
          p.makeMove(m);
        }
        if (l.key != null) check(p.parseUci(l.key) != 0, "key " + l.key + " is not legal");
      });
      if (l.key != null) {
        test("learn: engine finds " + l.name + " key " + l.key, () ->
            eq(l.key, moveToUci(best(l.fen, 6).bestMove)));
      }
    }

    System.out.printf("%n%d passed, %d failed%n", passed, failures.size());
    for (String f : failures) System.out.println("  " + f);
    System.exit(failures.isEmpty() ? 0 : 1);
  }
}
