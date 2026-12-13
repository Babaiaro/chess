package com.insidechess.engine;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Reads the app's Learn tab content (app/assets/learn.json) so EngineTests can check it: every
 * position and move must be legal, and the engine must agree with every puzzle's key move.
 */
final class LessonCheck {
  private LessonCheck() {}

  /** One lesson: a start FEN (the normal start if absent), moves to play, and an optional key move. */
  static final class Lesson {
    final String group;
    final String name;
    final String fen;
    final List<String> moves;
    final String key;

    Lesson(String group, String name, String fen, List<String> moves, String key) {
      this.group = group;
      this.name = name;
      this.fen = fen;
      this.moves = moves;
      this.key = key;
    }
  }

  @SuppressWarnings("unchecked")
  static List<Lesson> load(Path file) throws IOException {
    Object root = new Json(new String(Files.readAllBytes(file), StandardCharsets.UTF_8)).parse();
    List<Lesson> out = new ArrayList<>();
    for (Object g : (List<Object>) root) {
      Map<String, Object> group = (Map<String, Object>) g;
      for (Object i : (List<Object>) group.get("items")) {
        Map<String, Object> item = (Map<String, Object>) i;
        List<String> moves = new ArrayList<>();
        Object mv = item.get("moves");
        if (mv != null) for (Object m : (List<Object>) mv) moves.add((String) m);
        String fen = (String) item.get("fen");
        out.add(new Lesson((String) group.get("id"), (String) item.get("name"),
            fen != null ? fen : Position.START_FEN, moves, (String) item.get("key")));
      }
    }
    return out;
  }

  /** Group tab labels, in order. */
  @SuppressWarnings("unchecked")
  static List<String> tabs(Path file) throws IOException {
    Object root = new Json(new String(Files.readAllBytes(file), StandardCharsets.UTF_8)).parse();
    List<String> out = new ArrayList<>();
    for (Object g : (List<Object>) root) out.add((String) ((Map<String, Object>) g).get("tab"));
    return out;
  }

  /** A minimal JSON reader: objects, arrays, strings, numbers, true/false/null. */
  static final class Json {
    private final String s;
    private int i = 0;

    Json(String s) {
      this.s = s;
    }

    Object parse() {
      Object v = value();
      ws();
      if (i != s.length()) throw error("trailing text");
      return v;
    }

    private Object value() {
      ws();
      if (i >= s.length()) throw error("unexpected end");
      char c = s.charAt(i);
      switch (c) {
        case '{': return object();
        case '[': return array();
        case '"': return string();
        case 't': return literal("true", Boolean.TRUE);
        case 'f': return literal("false", Boolean.FALSE);
        case 'n': return literal("null", null);
        default: return number();
      }
    }

    private Map<String, Object> object() {
      Map<String, Object> m = new LinkedHashMap<>();
      i++;
      ws();
      if (peek('}')) return m;
      do {
        ws();
        String k = string();
        ws();
        expect(':');
        m.put(k, value());
        ws();
      } while (accept(','));
      expect('}');
      return m;
    }

    private List<Object> array() {
      List<Object> l = new ArrayList<>();
      i++;
      ws();
      if (peek(']')) return l;
      do {
        l.add(value());
        ws();
      } while (accept(','));
      expect(']');
      return l;
    }

    private String string() {
      expect('"');
      StringBuilder b = new StringBuilder();
      while (true) {
        if (i >= s.length()) throw error("unterminated string");
        char c = s.charAt(i++);
        if (c == '"') return b.toString();
        if (c != '\\') {
          b.append(c);
          continue;
        }
        char e = s.charAt(i++);
        switch (e) {
          case 'n': b.append('\n'); break;
          case 't': b.append('\t'); break;
          case 'r': b.append('\r'); break;
          case 'b': b.append('\b'); break;
          case 'f': b.append('\f'); break;
          case 'u': b.append((char) Integer.parseInt(s.substring(i, i + 4), 16)); i += 4; break;
          default: b.append(e);
        }
      }
    }

    private Object number() {
      int start = i;
      while (i < s.length() && "+-0123456789.eE".indexOf(s.charAt(i)) >= 0) i++;
      if (start == i) throw error("unexpected character");
      return Double.parseDouble(s.substring(start, i));
    }

    private Object literal(String word, Object v) {
      if (!s.startsWith(word, i)) throw error("expected " + word);
      i += word.length();
      return v;
    }

    private void ws() {
      while (i < s.length() && Character.isWhitespace(s.charAt(i))) i++;
    }

    private boolean peek(char c) {
      if (i < s.length() && s.charAt(i) == c) {
        i++;
        return true;
      }
      return false;
    }

    private boolean accept(char c) {
      ws();
      return peek(c);
    }

    private void expect(char c) {
      if (!peek(c)) throw error("expected '" + c + "'");
    }

    private IllegalArgumentException error(String msg) {
      return new IllegalArgumentException("JSON: " + msg + " at offset " + i);
    }
  }
}
