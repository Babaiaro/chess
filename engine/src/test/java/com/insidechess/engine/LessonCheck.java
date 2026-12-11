package com.insidechess.engine;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Plays through every lesson in the app's lessons.json with the real engine, so a lesson can never
 * ship with an illegal move, a "mate" that isn't checkmate, or a tactic the engine disagrees with.
 *
 * <p>Usage: {@code java LessonCheck [path/to/lessons.json]} (default: ../app/assets/lessons.json).
 * Exits with status 1 if anything is wrong.
 */
public final class LessonCheck {
  private static final List<String> errors = new ArrayList<>();

  public static void main(String[] args) throws Exception {
    Path file = Path.of(args.length > 0 ? args[0] : "../app/assets/lessons.json");
    Map<String, Object> root = obj(new Json(Files.readString(file, StandardCharsets.UTF_8)).value());

    Set<String> types = new HashSet<>();
    for (Object t : list(root.get("types"))) types.add(str(obj(t).get("id")));

    Set<String> ids = new HashSet<>();
    int lessons = 0;
    for (Object l : list(root.get("lessons"))) {
      Map<String, Object> lesson = obj(l);
      String id = str(lesson.get("id"));
      lessons++;
      if (!ids.add(id)) errors.add(id + ": duplicate lesson id");
      if (!types.contains(str(lesson.get("type")))) errors.add(id + ": unknown type " + lesson.get("type"));
      try {
        checkLesson(id, lesson);
      } catch (RuntimeException e) {
        errors.add(id + ": " + e.getMessage());
      }
    }

    for (String e : errors) System.out.println("  FAIL  " + e);
    System.out.printf("%d lessons checked, %d problems%n", lessons, errors.size());
    if (!errors.isEmpty()) System.exit(1);
  }

  private static void checkLesson(String id, Map<String, Object> lesson) {
    String fen = (String) lesson.get("fen");
    List<String> moves = new ArrayList<>();
    // "setup": moves already played before the lesson starts (e.g. a famous game up to the key moment)
    if (lesson.get("setup") != null) {
      for (Object u : list(lesson.get("setup"))) {
        @SuppressWarnings("unchecked")
        List<String> legalNow = (List<String>) EngineApi.describe(fen, moves).get("legal");
        if (!legalNow.contains(str(u))) throw new IllegalArgumentException("setup move " + u + " is not legal");
        moves.add(str(u));
      }
    }
    int player = -1;
    List<Object> steps = list(lesson.get("steps"));
    if (steps.isEmpty()) throw new IllegalArgumentException("no steps");

    for (int i = 0; i < steps.size(); i++) {
      Map<String, Object> step = obj(steps.get(i));
      String where = id + " step " + (i + 1);
      if (step.get("fen") != null) {
        fen = str(step.get("fen"));
        moves.clear();
        player = -1;
      }
      if (fen == null) throw new IllegalArgumentException(where + ": no position");
      String bad = EngineApi.validateFen(fen);
      if (bad != null) throw new IllegalArgumentException(where + ": bad FEN: " + bad);

      Map<String, Object> before = EngineApi.describe(fen, moves);
      int side = (Integer) before.get("side");
      if (player == -1) player = side;
      if (side != player) errors.add(where + ": it's the opponent's turn (a reply is missing?)");
      if (!((String) before.get("status")).isEmpty()) errors.add(where + ": game already over");

      String move = str(step.get("move"));
      List<String> accepted = new ArrayList<>();
      accepted.add(move);
      if (step.get("also") != null) for (Object a : list(step.get("also"))) accepted.add(str(a));

      @SuppressWarnings("unchecked")
      List<String> legal = (List<String>) before.get("legal");
      for (String a : accepted) {
        if (!legal.contains(a)) {
          errors.add(where + ": " + a + " is not legal");
          continue;
        }
        String status = (String) EngineApi.describe(fen, with(moves, a)).get("status");
        boolean mates = status.startsWith("Checkmate");
        if (Boolean.TRUE.equals(step.get("mate")) && !mates) errors.add(where + ": " + a + " is not checkmate");
        if (status.startsWith("Draw") || status.startsWith("Stalemate")) errors.add(where + ": " + a + " ends in " + status);
      }
      if (!legal.contains(move)) return;

      if (Boolean.TRUE.equals(step.get("best"))) {
        Position pos = Position.fromFen(fen);
        for (String u : moves) pos.makeMove(pos.parseUci(u));
        Search.Result r = new Search().search(pos, new Search.Options(10, 3000, 1));
        String best = Position.moveToUci(r.bestMove);
        if (!accepted.contains(best)) errors.add(where + ": engine prefers " + best + " over " + move);
      }

      moves.add(move);
      String reply = (String) step.get("reply");
      if (reply != null) {
        @SuppressWarnings("unchecked")
        List<String> replies = (List<String>) EngineApi.describe(fen, moves).get("legal");
        if (!replies.contains(reply)) {
          errors.add(where + ": reply " + reply + " is not legal");
          return;
        }
        moves.add(reply);
      }
    }
  }

  private static List<String> with(List<String> moves, String m) {
    List<String> out = new ArrayList<>(moves);
    out.add(m);
    return out;
  }

  @SuppressWarnings("unchecked")
  private static Map<String, Object> obj(Object o) {
    return (Map<String, Object>) o;
  }

  @SuppressWarnings("unchecked")
  private static List<Object> list(Object o) {
    return (List<Object>) o;
  }

  private static String str(Object o) {
    if (!(o instanceof String)) throw new IllegalArgumentException("expected a string, got " + o);
    return (String) o;
  }

  /** Just enough JSON for lessons.json: objects, arrays, strings, numbers, booleans and null. */
  private static final class Json {
    private final String s;
    private int i = 0;

    Json(String s) {
      this.s = s;
    }

    Object value() {
      ws();
      char c = s.charAt(i);
      if (c == '{') {
        i++;
        Map<String, Object> m = new LinkedHashMap<>();
        ws();
        if (s.charAt(i) == '}') {
          i++;
          return m;
        }
        while (true) {
          ws();
          String k = string();
          ws();
          expect(':');
          m.put(k, value());
          ws();
          if (s.charAt(i++) == '}') return m;
        }
      }
      if (c == '[') {
        i++;
        List<Object> l = new ArrayList<>();
        ws();
        if (s.charAt(i) == ']') {
          i++;
          return l;
        }
        while (true) {
          l.add(value());
          ws();
          if (s.charAt(i++) == ']') return l;
        }
      }
      if (c == '"') return string();
      if (s.startsWith("true", i)) {
        i += 4;
        return Boolean.TRUE;
      }
      if (s.startsWith("false", i)) {
        i += 5;
        return Boolean.FALSE;
      }
      if (s.startsWith("null", i)) {
        i += 4;
        return null;
      }
      int start = i;
      while (i < s.length() && "+-.eE0123456789".indexOf(s.charAt(i)) >= 0) i++;
      return Double.parseDouble(s.substring(start, i));
    }

    private String string() {
      expect('"');
      StringBuilder b = new StringBuilder();
      while (true) {
        char c = s.charAt(i++);
        if (c == '"') return b.toString();
        if (c == '\\') {
          char e = s.charAt(i++);
          switch (e) {
            case 'n': b.append('\n'); break;
            case 't': b.append('\t'); break;
            case 'u': b.append((char) Integer.parseInt(s.substring(i, i + 4), 16)); i += 4; break;
            default: b.append(e);
          }
        } else {
          b.append(c);
        }
      }
    }

    private void expect(char c) {
      if (s.charAt(i++) != c) throw new IllegalArgumentException("bad JSON at " + (i - 1) + ": expected " + c);
    }

    private void ws() {
      while (i < s.length() && Character.isWhitespace(s.charAt(i))) i++;
    }
  }
}
