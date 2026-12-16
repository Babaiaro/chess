package com.insidechess.server;

import com.insidechess.engine.EngineApi;
import com.sun.net.httpserver.HttpExchange;
import java.io.IOException;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Online games between two people: rooms that hold a game, its two seats and its moves. The
 * server checks every move with the engine, so a client can only play legal moves for its own
 * colour, and only on its turn.
 *
 * <ul>
 *   <li>POST /api/online/create {"color": "white"|"black"|"random"}: opens a room. Reply: the
 *       room code, your seat token and your colour.
 *   <li>POST /api/online/join {"room": "ABCDE"}: takes the free seat. Same reply.
 *   <li>POST /api/online/move {"room", "token", "move": "e2e4", "ply": n}: plays a move. ply is
 *       the number of moves played before it, so a duplicate or stale move is refused.
 *   <li>POST /api/online/resign {"room", "token"}
 *   <li>GET /api/online/state?room=ABCDE&amp;after=V: the room's state once its version is above
 *       V, waiting up to 20 seconds (long polling). after=-1 answers at once.
 * </ul>
 *
 * Every reply is {"result": ...} or {"error": "..."}. Rooms live in memory and are dropped after
 * a day without activity.
 */
final class OnlineRooms {
  private static final String CODE_CHARS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"; // no 0/O, 1/I/L
  private static final long IDLE_MS = 24L * 60 * 60 * 1000;
  private static final int MAX_ROOMS = 1000;
  private static final String START_FEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

  private final SecureRandom random = new SecureRandom();
  private final Map<String, Room> rooms = new ConcurrentHashMap<>();

  /** One game. Guarded by its own monitor; waiting pollers are woken with notifyAll. */
  private static final class Room {
    final String code;
    final String[] tokens = new String[2]; // [white, black]; null = seat free
    final List<String> moves = new ArrayList<>();
    String result = ""; // non-empty once the game is over
    long version = 0;
    long touched = System.currentTimeMillis();

    Room(String code) {
      this.code = code;
    }

    int colorOf(String token) {
      for (int c = 0; c < 2; c++) if (token != null && token.equals(tokens[c])) return c;
      throw new IllegalArgumentException("You are not playing in this room");
    }

    void changed() {
      version++;
      touched = System.currentTimeMillis();
      notifyAll();
    }

    Map<String, Object> state() {
      Map<String, Object> s = new LinkedHashMap<>();
      s.put("room", code);
      s.put("version", version);
      s.put("startFen", START_FEN);
      s.put("moves", new ArrayList<>(moves));
      s.put("whiteJoined", tokens[0] != null);
      s.put("blackJoined", tokens[1] != null);
      s.put("result", result);
      return s;
    }
  }

  void handle(HttpExchange ex) throws IOException {
    String method = ex.getRequestURI().getPath().substring("/api/online/".length());
    try {
      Object result;
      if (method.equals("state")) {
        result = state(WebServer.queryString(ex, "room"), WebServer.queryLong(ex, "after"));
      } else if (!ex.getRequestMethod().equals("POST")) {
        WebServer.sendJson(ex, 405, Collections.singletonMap("error", "use POST"));
        return;
      } else {
        Map<String, Object> a = WebServer.asMap(WebServer.Json.parse(WebServer.readBody(ex)));
        switch (method) {
          case "create": result = create(str(a, "color")); break;
          case "join": result = join(str(a, "room")); break;
          case "move": result = move(str(a, "room"), str(a, "token"), str(a, "move"), a.get("ply")); break;
          case "resign": result = resign(str(a, "room"), str(a, "token")); break;
          default:
            WebServer.sendJson(ex, 404, Collections.singletonMap("error", "unknown method " + method));
            return;
        }
      }
      WebServer.sendJson(ex, 200, Collections.singletonMap("result", result));
    } catch (IllegalArgumentException | IllegalStateException e) {
      WebServer.sendJson(ex, 400, Collections.singletonMap("error", String.valueOf(e.getMessage())));
    } catch (InterruptedException | RuntimeException e) {
      WebServer.sendJson(ex, 500, Collections.singletonMap("error", String.valueOf(e.getMessage())));
    }
  }

  // ------------------------------------------------------------------------------ actions

  private Map<String, Object> create(String color) {
    dropIdleRooms();
    if (rooms.size() >= MAX_ROOMS) throw new IllegalStateException("Too many open games; try later");
    int c;
    if ("white".equals(color)) c = 0;
    else if ("black".equals(color)) c = 1;
    else c = random.nextInt(2);
    Room room;
    do {
      room = new Room(randomCode());
    } while (rooms.putIfAbsent(room.code, room) != null);
    synchronized (room) {
      room.tokens[c] = randomToken();
      room.changed();
      return seat(room, c);
    }
  }

  private Map<String, Object> join(String code) {
    Room room = room(code);
    synchronized (room) {
      int free = room.tokens[0] == null ? 0 : room.tokens[1] == null ? 1 : -1;
      if (free < 0) throw new IllegalStateException("This game already has two players");
      room.tokens[free] = randomToken();
      room.changed();
      return seat(room, free);
    }
  }

  private Map<String, Object> move(String code, String token, String uci, Object ply) {
    Room room = room(code);
    synchronized (room) {
      int me = room.colorOf(token);
      if (!room.result.isEmpty()) throw new IllegalStateException("The game is over");
      if (room.tokens[0] == null || room.tokens[1] == null) {
        throw new IllegalStateException("Wait for your opponent to join");
      }
      if (!(ply instanceof Number) || ((Number) ply).intValue() != room.moves.size()) {
        throw new IllegalStateException("The game has moved on; refresh");
      }
      Map<String, Object> pos = EngineApi.describe(START_FEN, room.moves);
      if (((Number) pos.get("side")).intValue() != me) throw new IllegalStateException("Not your turn");
      if (!((List<?>) pos.get("legal")).contains(uci)) throw new IllegalArgumentException("Illegal move " + uci);
      room.moves.add(uci);
      room.result = (String) EngineApi.describe(START_FEN, room.moves).get("status");
      room.changed();
      return room.state();
    }
  }

  private Map<String, Object> resign(String code, String token) {
    Room room = room(code);
    synchronized (room) {
      int me = room.colorOf(token);
      if (room.result.isEmpty()) {
        room.result = (me == 0 ? "White" : "Black") + " resigned: " + (me == 0 ? "Black" : "White") + " wins";
        room.changed();
      }
      return room.state();
    }
  }

  private Map<String, Object> state(String code, long after) throws InterruptedException {
    Room room = room(code);
    synchronized (room) {
      long deadline = System.currentTimeMillis() + 20_000;
      while (after >= 0 && room.version <= after) {
        long left = deadline - System.currentTimeMillis();
        if (left <= 0) break;
        room.wait(left);
      }
      return room.state();
    }
  }

  // ------------------------------------------------------------------------------ helpers

  private static Map<String, Object> seat(Room room, int color) {
    Map<String, Object> s = new LinkedHashMap<>();
    s.put("room", room.code);
    s.put("token", room.tokens[color]);
    s.put("color", color);
    return s;
  }

  private Room room(String code) {
    Room r = code == null ? null : rooms.get(code.trim().toUpperCase());
    if (r == null) throw new IllegalArgumentException("No game with code " + code);
    return r;
  }

  private void dropIdleRooms() {
    long now = System.currentTimeMillis();
    for (Iterator<Room> it = rooms.values().iterator(); it.hasNext(); ) {
      if (now - it.next().touched > IDLE_MS) it.remove();
    }
  }

  private String randomCode() {
    StringBuilder b = new StringBuilder();
    for (int i = 0; i < 5; i++) b.append(CODE_CHARS.charAt(random.nextInt(CODE_CHARS.length())));
    return b.toString();
  }

  private String randomToken() {
    StringBuilder b = new StringBuilder();
    for (int i = 0; i < 16; i++) b.append(String.format("%02x", random.nextInt(256)));
    return b.toString();
  }

  private static String str(Map<String, Object> a, String key) {
    Object v = a.get(key);
    return v instanceof String ? (String) v : null;
  }
}
