package com.insidechess.server;

import com.insidechess.engine.EngineApi;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.lang.reflect.Array;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.NetworkInterface;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executors;

/**
 * Runs the chess engine behind a small local web server, so the Flutter app can use it from a
 * browser (or the Linux desktop build). It plays the role MainActivity.java plays on Android.
 *
 * <ul>
 *   <li>POST /api/{describe,validateFen,trace,search,stop,clear} with a JSON body: the same
 *       methods and arguments as the Android method channel. The reply is {"result": ...} or
 *       {"error": "..."}.
 *   <li>GET /api/events?after=N: search events ("info", "done") numbered above N. Waits up to 20
 *       seconds for one to arrive (long polling). after=-1 returns the current number at once.
 *   <li>/api/online/...: games between two people over the network (see {@link OnlineRooms}).
 *   <li>Anything else is a file from the Flutter web build folder given on the command line.
 * </ul>
 *
 * Usage: java -cp ... com.insidechess.server.WebServer [port] [web-folder] [host]
 *
 * <p>By default only this computer can connect. Give host 0.0.0.0 to let other devices on the
 * network in (to play a friend online, for example).
 */
public final class WebServer {
  private static final int KEEP_EVENTS = 500;

  private final EngineApi engine = new EngineApi();
  private final Deque<Object[]> events = new ArrayDeque<>(); // {seq (Long), event (Map)}
  private long lastSeq = 0;
  private final Path webRoot;

  private WebServer(Path webRoot) {
    this.webRoot = webRoot;
  }

  public static void main(String[] args) throws IOException {
    int port = args.length > 0 ? Integer.parseInt(args[0]) : 8080;
    Path web = Paths.get(args.length > 1 ? args[1] : "app/build/web").toAbsolutePath().normalize();
    String host = args.length > 2 ? args[2] : "";
    WebServer app = new WebServer(web);
    OnlineRooms online = new OnlineRooms();
    // Unless a host is given, only this computer can connect.
    InetSocketAddress addr =
        host.isEmpty()
            ? new InetSocketAddress(InetAddress.getLoopbackAddress(), port)
            : new InetSocketAddress(host, port);
    HttpServer server = HttpServer.create(addr, 0);
    server.createContext("/api/online/", online::handle);
    server.createContext("/api/", app::handleApi);
    server.createContext("/", app::handleFile);
    server.setExecutor(Executors.newCachedThreadPool());
    server.start();
    System.out.println("Chess engine server: http://localhost:" + port + "/  (serving " + web + ")");
    if (!host.isEmpty()) printNetworkAddresses(port);
  }

  /** Lists the addresses other devices on the network can use to reach this server. */
  private static void printNetworkAddresses(int port) {
    try {
      for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
        if (!ni.isUp() || ni.isLoopback()) continue;
        for (InetAddress a : Collections.list(ni.getInetAddresses())) {
          if (a instanceof Inet4Address) {
            System.out.println("  on your network:  http://" + a.getHostAddress() + ":" + port + "/");
          }
        }
      }
    } catch (IOException e) {
      // Only a convenience; the server runs anyway.
    }
  }

  // ----------------------------------------------------------------------------------- API

  private void handleApi(HttpExchange ex) throws IOException {
    String method = ex.getRequestURI().getPath().substring("/api/".length());
    try {
      if (method.equals("events")) {
        sendJson(ex, 200, eventsAfter(queryLong(ex, "after"), 20_000));
        return;
      }
      if (!ex.getRequestMethod().equals("POST")) {
        sendJson(ex, 405, Collections.singletonMap("error", "use POST"));
        return;
      }
      Map<String, Object> args = asMap(Json.parse(readBody(ex)));
      Map<String, Object> reply = new LinkedHashMap<>();
      reply.put("result", call(method, args));
      sendJson(ex, 200, reply);
    } catch (UnknownMethod e) {
      sendJson(ex, 404, Collections.singletonMap("error", "unknown method " + method));
    } catch (RuntimeException | InterruptedException e) {
      sendJson(ex, 500, Collections.singletonMap("error", String.valueOf(e.getMessage())));
    }
  }

  private Object call(String method, Map<String, Object> a) {
    switch (method) {
      case "describe":
        return EngineApi.describe(str(a, "fen"), moves(a));
      case "validateFen":
        return EngineApi.validateFen(str(a, "fen"));
      case "trace":
        return EngineApi.trace(str(a, "fen"), moves(a), num(a, "depth"));
      case "search":
        engine.startSearch(
            num(a, "id"), str(a, "fen"), moves(a), num(a, "maxDepth"), num(a, "timeMs"),
            num(a, "multiPV"), this::addEvent);
        return null;
      case "stop":
        engine.stop();
        return null;
      case "clear":
        engine.clear();
        return null;
      default:
        throw new UnknownMethod();
    }
  }

  private static final class UnknownMethod extends RuntimeException {}

  private synchronized void addEvent(Map<String, Object> event) {
    events.addLast(new Object[] {++lastSeq, event});
    while (events.size() > KEEP_EVENTS) events.removeFirst();
    notifyAll();
  }

  /** {"last": seq, "events": [...]}: events newer than {@code after}, waiting for one if none. */
  private synchronized Map<String, Object> eventsAfter(long after, long waitMs)
      throws InterruptedException {
    Map<String, Object> reply = new LinkedHashMap<>();
    reply.put("last", lastSeq);
    if (after < 0) { // the client is only syncing up with the counter
      reply.put("events", Collections.emptyList());
      return reply;
    }
    if (after > lastSeq) after = 0; // the server restarted; start over
    long deadline = System.currentTimeMillis() + waitMs;
    while (lastSeq <= after) {
      long left = deadline - System.currentTimeMillis();
      if (left <= 0) break;
      wait(left);
    }
    List<Object> out = new ArrayList<>();
    for (Object[] e : events) if ((Long) e[0] > after) out.add(e[1]);
    reply.put("last", lastSeq);
    reply.put("events", out);
    return reply;
  }

  // --------------------------------------------------------------------------------- files

  private void handleFile(HttpExchange ex) throws IOException {
    String path = ex.getRequestURI().getPath();
    Path file = webRoot.resolve(path.substring(1)).normalize();
    if (!file.startsWith(webRoot)) {
      send(ex, 403, "text/plain", "forbidden".getBytes(StandardCharsets.UTF_8));
      return;
    }
    if (Files.isDirectory(file)) file = file.resolve("index.html");
    if (!Files.isRegularFile(file)) {
      String msg =
          path.equals("/")
              ? "No web build found in " + webRoot + ". Run: cd app && flutter build web"
              : "not found";
      send(ex, 404, "text/plain", msg.getBytes(StandardCharsets.UTF_8));
      return;
    }
    ex.getResponseHeaders().set("Cache-Control", "no-cache");
    send(ex, 200, contentType(file.getFileName().toString()), Files.readAllBytes(file));
  }

  private static String contentType(String name) {
    String n = name.toLowerCase();
    if (n.endsWith(".html")) return "text/html; charset=utf-8";
    if (n.endsWith(".js") || n.endsWith(".mjs")) return "text/javascript";
    if (n.endsWith(".json")) return "application/json";
    if (n.endsWith(".css")) return "text/css";
    if (n.endsWith(".wasm")) return "application/wasm";
    if (n.endsWith(".png")) return "image/png";
    if (n.endsWith(".svg")) return "image/svg+xml";
    if (n.endsWith(".ttf")) return "font/ttf";
    if (n.endsWith(".otf")) return "font/otf";
    return "application/octet-stream";
  }

  // ------------------------------------------------------------------------------- helpers

  static void sendJson(HttpExchange ex, int status, Object body) throws IOException {
    send(ex, status, "application/json", Json.write(body).getBytes(StandardCharsets.UTF_8));
  }

  private static void send(HttpExchange ex, int status, String type, byte[] body)
      throws IOException {
    ex.getResponseHeaders().set("Content-Type", type);
    ex.sendResponseHeaders(status, body.length);
    try (OutputStream out = ex.getResponseBody()) {
      out.write(body);
    }
  }

  static String readBody(HttpExchange ex) throws IOException {
    try (InputStream in = ex.getRequestBody()) {
      String s = new String(in.readAllBytes(), StandardCharsets.UTF_8);
      return s.isEmpty() ? "{}" : s;
    }
  }

  static long queryLong(HttpExchange ex, String name) { // missing: -1
    String v = queryString(ex, name);
    return v == null ? -1 : Long.parseLong(v);
  }

  static String queryString(HttpExchange ex, String name) { // missing: null
    String q = ex.getRequestURI().getQuery();
    if (q != null) {
      for (String part : q.split("&")) {
        if (part.startsWith(name + "=")) return part.substring(name.length() + 1);
      }
    }
    return null;
  }

  @SuppressWarnings("unchecked")
  static Map<String, Object> asMap(Object o) {
    if (!(o instanceof Map)) throw new IllegalArgumentException("expected a JSON object");
    return (Map<String, Object>) o;
  }

  private static String str(Map<String, Object> a, String key) {
    return (String) a.get(key);
  }

  private static int num(Map<String, Object> a, String key) {
    Object v = a.get(key);
    return v == null ? 0 : ((Number) v).intValue();
  }

  private static List<String> moves(Map<String, Object> a) {
    List<String> out = new ArrayList<>();
    Object v = a.get("moves");
    if (v instanceof List) for (Object m : (List<?>) v) out.add((String) m);
    return out;
  }

  // ---------------------------------------------------------------------------------- JSON

  /** Just enough JSON for this protocol: objects, arrays, strings, numbers, booleans, null. */
  static final class Json {
    private final String s;
    private int i;

    private Json(String s) {
      this.s = s;
    }

    static Object parse(String text) {
      Json p = new Json(text);
      Object v = p.value();
      p.ws();
      if (p.i != text.length()) throw p.error();
      return v;
    }

    private Object value() {
      ws();
      if (i >= s.length()) throw error();
      char c = s.charAt(i);
      if (c == '{') {
        i++;
        Map<String, Object> m = new LinkedHashMap<>();
        ws();
        if (peek('}')) return m;
        do {
          ws();
          String k = string();
          ws();
          expect(':');
          m.put(k, value());
          ws();
        } while (peek(','));
        expect('}');
        return m;
      }
      if (c == '[') {
        i++;
        List<Object> l = new ArrayList<>();
        ws();
        if (peek(']')) return l;
        do {
          l.add(value());
          ws();
        } while (peek(','));
        expect(']');
        return l;
      }
      if (c == '"') return string();
      if (s.startsWith("true", i)) {
        i += 4;
        return true;
      }
      if (s.startsWith("false", i)) {
        i += 5;
        return false;
      }
      if (s.startsWith("null", i)) {
        i += 4;
        return null;
      }
      int start = i;
      while (i < s.length() && "+-0123456789.eE".indexOf(s.charAt(i)) >= 0) i++;
      if (start == i) throw error();
      String n = s.substring(start, i);
      if (n.contains(".") || n.contains("e") || n.contains("E")) return Double.parseDouble(n);
      return Long.parseLong(n);
    }

    private String string() {
      expect('"');
      StringBuilder b = new StringBuilder();
      while (true) {
        if (i >= s.length()) throw error();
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
          case 'u':
            b.append((char) Integer.parseInt(s.substring(i, i + 4), 16));
            i += 4;
            break;
          default: b.append(e);
        }
      }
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

    private void expect(char c) {
      if (!peek(c)) throw error();
    }

    private IllegalArgumentException error() {
      return new IllegalArgumentException("bad JSON at position " + i);
    }

    static String write(Object o) {
      StringBuilder b = new StringBuilder();
      write(b, o);
      return b.toString();
    }

    private static void write(StringBuilder b, Object o) {
      if (o == null) {
        b.append("null");
      } else if (o instanceof String) {
        quote(b, (String) o);
      } else if (o instanceof Number || o instanceof Boolean) {
        b.append(o);
      } else if (o instanceof Map) {
        b.append('{');
        boolean first = true;
        for (Map.Entry<?, ?> e : ((Map<?, ?>) o).entrySet()) {
          if (!first) b.append(',');
          first = false;
          quote(b, String.valueOf(e.getKey()));
          b.append(':');
          write(b, e.getValue());
        }
        b.append('}');
      } else if (o instanceof Iterable) {
        b.append('[');
        boolean first = true;
        for (Object v : (Iterable<?>) o) {
          if (!first) b.append(',');
          first = false;
          write(b, v);
        }
        b.append(']');
      } else if (o.getClass().isArray()) {
        b.append('[');
        for (int k = 0, n = Array.getLength(o); k < n; k++) {
          if (k > 0) b.append(',');
          write(b, Array.get(o, k));
        }
        b.append(']');
      } else {
        quote(b, o.toString());
      }
    }

    private static void quote(StringBuilder b, String v) {
      b.append('"');
      for (int k = 0; k < v.length(); k++) {
        char c = v.charAt(k);
        switch (c) {
          case '"': b.append("\\\""); break;
          case '\\': b.append("\\\\"); break;
          case '\n': b.append("\\n"); break;
          case '\r': b.append("\\r"); break;
          case '\t': b.append("\\t"); break;
          default:
            if (c < 0x20) b.append(String.format("\\u%04x", (int) c));
            else b.append(c);
        }
      }
      b.append('"');
    }
  }
}
