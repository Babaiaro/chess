// Online games against a friend, through the game rooms on the engine server
// (engine/.../server/OnlineRooms.java). One player creates a room and shares its
// code or link; the other joins it. Moves go to the server, which checks them,
// and each player long-polls the room to hear about the other's moves.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// The game's clock as the server reported it.
class OnlineClock {
  OnlineClock.fromJson(Map<String, Object?> m)
      : initialMs = (m['initialMs'] as num).toInt(),
        incrementMs = (m['incrementMs'] as num).toInt(),
        whiteMs = (m['whiteMs'] as num).toInt(),
        blackMs = (m['blackMs'] as num).toInt(),
        running = (m['running'] as num).toInt();

  final int initialMs;
  final int incrementMs;

  /// Time left for each side when this state was received.
  final int whiteMs;
  final int blackMs;

  /// The colour whose clock is ticking, or -1.
  final int running;

  /// When this state arrived; the running clock counts down from here.
  final DateTime received = DateTime.now();

  /// Time left for [color] right now, as best this device can tell (the server decides).
  int msLeft(int color) {
    final base = color == 0 ? whiteMs : blackMs;
    if (running != color) return base;
    return (base - DateTime.now().difference(received).inMilliseconds).clamp(0, base);
  }

  /// "5+3", "10 min".
  String get label {
    final min = initialMs / 60000;
    final m = min == min.roundToDouble() ? '${min.round()}' : min.toStringAsFixed(1);
    return incrementMs > 0 ? '$m+${incrementMs ~/ 1000}' : '$m min';
  }
}

/// A time control to pick when creating a game: [minutes] each, plus [increment] seconds per move.
class TimeControl {
  const TimeControl(this.minutes, this.increment, this.label);
  final int minutes;
  final int increment;
  final String label;
}

const timeControls = [
  TimeControl(0, 0, 'No clock'),
  TimeControl(3, 2, '3 + 2 blitz'),
  TimeControl(5, 0, '5 min blitz'),
  TimeControl(5, 3, '5 + 3 blitz'),
  TimeControl(10, 0, '10 min rapid'),
  TimeControl(15, 10, '15 + 10 rapid'),
  TimeControl(30, 0, '30 min'),
];

/// The room as the server last described it.
class OnlineState {
  OnlineState.fromJson(Map<String, Object?> m)
      : room = m['room'] as String,
        version = (m['version'] as num).toInt(),
        startFen = m['startFen'] as String,
        moves = (m['moves'] as List<Object?>).cast<String>(),
        whiteJoined = m['whiteJoined'] as bool,
        blackJoined = m['blackJoined'] as bool,
        result = m['result'] as String,
        clock = m['clock'] == null ? null : OnlineClock.fromJson(m['clock'] as Map<String, Object?>);

  final String room;
  final int version;
  final String startFen;
  final List<String> moves;
  final bool whiteJoined;
  final bool blackJoined;

  /// Non-empty once the game is over ("Checkmate: White wins", "Black resigned: ...").
  final String result;

  /// Null when the game has no clock.
  final OnlineClock? clock;

  bool get bothJoined => whiteJoined && blackJoined;
}

/// One seat in one room: create or join, then send moves and listen for updates.
class OnlineGame {
  OnlineGame._(this.room, this.color, this._token);

  /// The server's address: where the web page came from, else this computer.
  static final Uri _base = kIsWeb ? Uri.base.resolve('/api/online/') : Uri.parse('http://localhost:8080/api/online/');
  static final _client = http.Client();

  /// The room code, like "K7QXM".
  final String room;

  /// The colour you play (0 = White, 1 = Black).
  final int color;
  final String _token;

  final _states = StreamController<OnlineState>.broadcast();
  bool _closed = false;

  /// Every new state of the room, starting with the current one.
  Stream<OnlineState> get states => _states.stream;

  /// A link that opens the app straight into this room.
  static Uri inviteLink(String room) =>
      Uri.base.removeFragment().replace(queryParameters: {'room': room});

  /// Opens a new room. [color] is "white", "black" or "random".
  static Future<OnlineGame> create(String color, TimeControl tc) async => _seat(await _post('create', {
        'color': color,
        'minutes': tc.minutes,
        'increment': tc.increment,
      }));

  /// Takes the free seat in someone's room.
  static Future<OnlineGame> join(String room) async => _seat(await _post('join', {'room': room.trim()}));

  static OnlineGame _seat(Object? r) {
    final m = r as Map<String, Object?>;
    final g = OnlineGame._(m['room'] as String, (m['color'] as num).toInt(), m['token'] as String);
    g._poll();
    return g;
  }

  /// Sends a move. [ply] is how many moves were played before it.
  Future<void> move(String uci, int ply) async =>
      _push(await _post('move', {'room': room, 'token': _token, 'move': uci, 'ply': ply}));

  Future<void> resign() async => _push(await _post('resign', {'room': room, 'token': _token}));

  /// Stops listening to the room.
  void close() {
    _closed = true;
    _states.close();
  }

  void _push(Object? state) {
    if (!_closed) _states.add(OnlineState.fromJson(state as Map<String, Object?>));
  }

  Future<void> _poll() async {
    var version = -1;
    while (!_closed) {
      try {
        final res = await _client.get(_base.resolve('state?room=$room&after=$version'));
        final s = OnlineState.fromJson(_result(res) as Map<String, Object?>);
        if (s.version != version && !_closed) {
          version = s.version;
          _states.add(s);
        }
      } catch (e) {
        debugPrint('Online game: $e; retrying');
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  static Future<Object?> _post(String method, Map<String, Object?> args) async {
    final res = await _client.post(
      _base.resolve(method),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(args),
    );
    return _result(res);
  }

  static Object? _result(http.Response res) {
    final body = jsonDecode(res.body) as Map<String, Object?>;
    if (res.statusCode != 200) throw OnlineError(body['error'] as String? ?? 'Server error ${res.statusCode}');
    return body['result'];
  }
}

class OnlineError implements Exception {
  OnlineError(this.message);
  final String message;

  @override
  String toString() => message;
}
