// Online games against a friend, through the game rooms on the engine server
// (engine/.../server/OnlineRooms.java). One player creates a room and shares its
// code or link; the other joins it. Moves go to the server, which checks them,
// and each player long-polls the room to hear about the other's moves.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// The room as the server last described it.
class OnlineState {
  OnlineState.fromJson(Map<String, Object?> m)
      : room = m['room'] as String,
        version = (m['version'] as num).toInt(),
        startFen = m['startFen'] as String,
        moves = (m['moves'] as List<Object?>).cast<String>(),
        whiteJoined = m['whiteJoined'] as bool,
        blackJoined = m['blackJoined'] as bool,
        result = m['result'] as String;

  final String room;
  final int version;
  final String startFen;
  final List<String> moves;
  final bool whiteJoined;
  final bool blackJoined;

  /// Non-empty once the game is over ("Checkmate: White wins", "Black resigned: ...").
  final String result;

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
  static Future<OnlineGame> create(String color) async => _seat(await _post('create', {'color': color}));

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
