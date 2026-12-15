// Talks to the Java chess engine (engine/ at the repository root): through Flutter platform
// channels on Android (android/.../MainActivity.java), over HTTP elsewhere (WebServer.java).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const white = 0;
const black = 1;

const initialFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// Piece codes match the engine: (color << 3) | type, 0 = empty.
int pieceType(int piece) => piece & 7;
int pieceColor(int piece) => piece >> 3;

/// Board index (rank * 8 + file) of a square name like "e4".
int squareIndex(String name) =>
    (name.codeUnitAt(1) - 49) * 8 + (name.codeUnitAt(0) - 97);

int uciFrom(String uci) => squareIndex(uci.substring(0, 2));
int uciTo(String uci) => squareIndex(uci.substring(2, 4));

/// Promotion piece type of a UCI move (0 if none).
int uciPromo(String uci) => uci.length > 4 ? ' pnbrqk'.indexOf(uci[4]) : 0;

// Values from the platform channel arrive as Map<Object?, Object?> and
// List<Object?>; these helpers keep the parsing below readable.
Map<Object?, Object?> _map(Object? o) => o as Map<Object?, Object?>;
List<Object?> _list(Object? o) => o as List<Object?>;
List<int> _ints(Object? o) => _list(o).map((e) => (e as num).toInt()).toList();
List<String> _strings(Object? o) => _list(o).cast<String>();
int _int(Object? o) => (o as num).toInt();

class EvalTerm {
  EvalTerm(this.name, this.white, this.black);
  final String name;
  final int white;
  final int black;
}

class EvalBreakdown {
  EvalBreakdown.fromMap(Map<Object?, Object?> m)
      : total = _int(m['total']),
        phase = _int(m['phase']),
        terms = _list(m['terms']).map((t) {
          final tm = _map(t);
          return EvalTerm(tm['name'] as String, _int(tm['white']), _int(tm['black']));
        }).toList(),
        squares = _ints(m['squares']);

  /// Final score from White's point of view, in centipawns.
  final int total;

  /// 0 = pure endgame, 24 = all pieces on the board.
  final int phase;
  final List<EvalTerm> terms;

  /// Piece-square contribution per square (White positive), indexed rank*8+file.
  final List<int> squares;
}

/// Everything the UI needs to draw one position, computed by the engine.
class GameState {
  GameState.fromMap(Map<Object?, Object?> m)
      : board = _ints(m['board']),
        side = _int(m['side']),
        fen = m['fen'] as String,
        fullmove = _int(m['fullmove']),
        startSide = _int(m['startSide']),
        startFullmove = _int(m['startFullmove']),
        san = _strings(m['san']),
        inCheck = m['inCheck'] as bool,
        checkSquare = _int(m['checkSquare']),
        legal = _strings(m['legal']),
        status = m['status'] as String,
        eval = EvalBreakdown.fromMap(_map(m['eval'])),
        control = _ints(m['control']);

  /// 64 piece codes, indexed rank*8+file.
  final List<int> board;
  final int side;
  final String fen;
  final int fullmove;
  final int startSide;
  final int startFullmove;

  /// The game's moves in algebraic notation.
  final List<String> san;
  final bool inCheck;
  final int checkSquare;

  /// Legal moves in UCI notation ("e2e4", "e7e8q").
  final List<String> legal;

  /// Non-empty when the game is over ("Checkmate: White wins", ...).
  final String status;
  final EvalBreakdown eval;

  /// White attackers minus Black attackers, per square.
  final List<int> control;

  bool get over => status.isNotEmpty;
}

class SearchLine {
  const SearchLine({required this.score, this.mate, required this.pv, this.san = const []});

  SearchLine.fromMap(Map<Object?, Object?> m)
      : score = _int(m['score']),
        mate = m['mate'] == null ? null : _int(m['mate']),
        pv = _strings(m['pv']),
        san = _strings(m['san']);

  /// Centipawns from the side-to-move's view.
  final int score;

  /// Moves to mate (positive = side to move mates), or null.
  final int? mate;
  final List<String> pv;
  final List<String> san;
}

class SearchStats {
  SearchStats.fromMap(Map<Object?, Object?> m)
      : nodes = _int(m['nodes']),
        qnodes = _int(m['qnodes']),
        ttProbes = _int(m['ttProbes']),
        ttHits = _int(m['ttHits']),
        ttCutoffs = _int(m['ttCutoffs']),
        betaCutoffs = _int(m['betaCutoffs']),
        firstMoveCutoffs = _int(m['firstMoveCutoffs']),
        nullCutoffs = _int(m['nullCutoffs']),
        lmrReductions = _int(m['lmrReductions']),
        lmrResearches = _int(m['lmrResearches']),
        pvsResearches = _int(m['pvsResearches']);

  final int nodes;
  final int qnodes;
  final int ttProbes;
  final int ttHits;
  final int ttCutoffs;
  final int betaCutoffs;
  final int firstMoveCutoffs;
  final int nullCutoffs;
  final int lmrReductions;
  final int lmrResearches;
  final int pvsResearches;
}

class SearchInfo {
  SearchInfo.fromMap(Map<Object?, Object?> m)
      : depth = _int(m['depth']),
        seldepth = _int(m['seldepth']),
        timeMs = _int(m['timeMs']),
        nps = _int(m['nps']),
        lines = _list(m['lines']).map((l) => SearchLine.fromMap(_map(l))).toList(),
        stats = SearchStats.fromMap(_map(m['stats']));

  final int depth;
  final int seldepth;
  final int timeMs;
  final int nps;
  final List<SearchLine> lines;
  final SearchStats stats;
}

class TraceNode {
  TraceNode.fromMap(Map<Object?, Object?> m)
      : id = _int(m['id']),
        san = m['san'] as String,
        value = m['value'] == null ? null : _int(m['value']),
        alpha = _int(m['alpha']),
        beta = _int(m['beta']),
        outcome = m['outcome'] as String,
        skipped = _int(m['skipped']),
        leaf = m['leaf'] as bool,
        children = _list(m['children']).map((c) => TraceNode.fromMap(_map(c))).toList();

  final int id;
  final String san;

  /// Value of this move for the player who played it; null if it was skipped.
  final int? value;

  /// The parent's [alpha, beta] window when this move was tried, from the mover's view.
  final int alpha;
  final int beta;

  /// "new best", "cutoff", "not better" or "unexplored".
  final String outcome;

  /// Sibling moves skipped because this move caused a cutoff.
  final int skipped;
  final bool leaf;
  final List<TraceNode> children;
}

class TraceResult {
  TraceResult.fromMap(Map<Object?, Object?> m)
      : children = _list(m['children']).map((c) => TraceNode.fromMap(_map(c))).toList(),
        nodes = _int(m['nodes']),
        truncated = m['truncated'] as bool,
        bestSan = m['bestSan'] as String,
        score = _int(m['score']);

  final List<TraceNode> children;
  final int nodes;
  final bool truncated;
  final String bestSan;
  final int score;
}

/// Talks to the engine. On Android it uses platform channels to MainActivity.java; everywhere
/// else (browser, desktop) it uses HTTP to the local engine server, engine/.../WebServer.java,
/// which serves the web build from the same address.
class EngineChannel {
  static final _EngineTransport _t =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android ? _PlatformTransport() : _HttpTransport();

  static Stream<Map<Object?, Object?>> get events => _t.events;

  static Future<GameState> describe(String fen, List<String> moves) async =>
      GameState.fromMap(_map(await _t.call('describe', {'fen': fen, 'moves': moves})));

  /// Null if the FEN is valid, otherwise the reason it isn't.
  static Future<String?> validateFen(String fen) async => await _t.call('validateFen', {'fen': fen}) as String?;

  static Future<TraceResult> trace(String fen, List<String> moves, int depth) async =>
      TraceResult.fromMap(_map(await _t.call('trace', {'fen': fen, 'moves': moves, 'depth': depth})));

  static Future<void> search({
    required int id,
    required String fen,
    required List<String> moves,
    required int maxDepth,
    required int timeMs,
    required int multiPV,
  }) async {
    await _t.call('search', {
      'id': id,
      'fen': fen,
      'moves': moves,
      'maxDepth': maxDepth,
      'timeMs': timeMs,
      'multiPV': multiPV,
    });
  }

  static Future<void> stop() async => _t.call('stop');
  static Future<void> clear() async => _t.call('clear');
}

abstract class _EngineTransport {
  Stream<Map<Object?, Object?>> get events;
  Future<Object?> call(String method, [Map<String, Object?> args = const {}]);
}

/// Android: MethodChannel calls and an EventChannel stream, answered by MainActivity.java.
class _PlatformTransport implements _EngineTransport {
  static const _methods = MethodChannel('insidechess/engine');
  static const _eventChannel = EventChannel('insidechess/search');

  @override
  late final Stream<Map<Object?, Object?>> events = _eventChannel.receiveBroadcastStream().map(_map);

  @override
  Future<Object?> call(String method, [Map<String, Object?> args = const {}]) =>
      _methods.invokeMethod<Object?>(method, args);
}

/// Browser and desktop: POST /api/<method> with JSON, and long-poll GET /api/events for search
/// progress. In a browser the server is wherever the page came from; elsewhere localhost:8080.
class _HttpTransport implements _EngineTransport {
  _HttpTransport() : _base = kIsWeb ? Uri.base.resolve('/api/') : Uri.parse('http://localhost:8080/api/');

  final Uri _base;
  final _client = http.Client();
  final _controller = StreamController<Map<Object?, Object?>>.broadcast();
  bool _polling = false;
  int _last = -1; // -1: not yet synced with the server's event counter

  @override
  Stream<Map<Object?, Object?>> get events {
    if (!_polling) {
      _polling = true;
      _poll();
    }
    return _controller.stream;
  }

  Future<void> _poll() async {
    while (true) {
      try {
        // The first request only learns the current counter, so old events aren't replayed.
        final res = await _client.get(_base.resolve('events?after=$_last'));
        final body = jsonDecode(res.body) as Map<String, Object?>;
        final last = _int(body['last']);
        if (_last >= 0) {
          for (final e in _list(body['events'])) {
            _controller.add(_map(e));
          }
        }
        _last = last;
      } catch (e) {
        debugPrint('Engine server unreachable ($e); retrying');
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }

  @override
  Future<Object?> call(String method, [Map<String, Object?> args = const {}]) async {
    final res = await _client.post(
      _base.resolve(method),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(args),
    );
    final body = jsonDecode(res.body) as Map<String, Object?>;
    if (res.statusCode != 200) {
      throw PlatformException(code: 'engine', message: body['error'] as String?);
    }
    return body['result'];
  }
}

/// A search request: the game so far plus search limits.
class EngineSearch {
  const EngineSearch({
    required this.fen,
    required this.moves,
    required this.side,
    required this.maxDepth,
    required this.timeMs,
    required this.multiPV,
  });

  final String fen;
  final List<String> moves;
  final int side;
  final int maxDepth;
  final int timeMs;
  final int multiPV;
}

/// Owns the running search and the progress it reports, for the UI to listen to.
class EngineController extends ChangeNotifier {
  EngineController() {
    _sub = EngineChannel.events.listen(_onEvent);
  }

  late final StreamSubscription<Map<Object?, Object?>> _sub;
  int _currentId = 0;
  void Function(String? best, SearchInfo? info)? _onDone;

  bool thinking = false;
  SearchInfo? info;
  List<SearchInfo> depthLog = [];

  /// Side to move in the position being searched.
  int searchSide = white;

  void _onEvent(Map<Object?, Object?> msg) {
    if (_int(msg['id']) != _currentId) return; // stale result from an old search
    final rawInfo = msg['info'];
    if (msg['type'] == 'info') {
      final i = SearchInfo.fromMap(_map(rawInfo));
      info = i;
      depthLog = [...depthLog, i];
      notifyListeners();
    } else {
      if (rawInfo != null) info = SearchInfo.fromMap(_map(rawInfo));
      thinking = false;
      final cb = _onDone;
      _onDone = null;
      notifyListeners();
      cb?.call(msg['bestMove'] as String?, rawInfo != null ? info : null);
    }
  }

  /// [done] gets the best move and the final search info (all candidate lines).
  void start(EngineSearch s, [void Function(String? best, SearchInfo? info)? done]) {
    final id = ++_currentId;
    _onDone = done;
    info = null;
    depthLog = [];
    searchSide = s.side;
    thinking = true;
    notifyListeners();
    EngineChannel.search(
      id: id,
      fen: s.fen,
      moves: s.moves,
      maxDepth: s.maxDepth,
      timeMs: s.timeMs,
      multiPV: s.multiPV,
    );
  }

  void stop() {
    _currentId++;
    _onDone = null;
    final wasThinking = thinking;
    thinking = false;
    EngineChannel.stop();
    if (wasThinking) notifyListeners();
  }

  /// Stops and forgets everything (new game).
  void reset() {
    stop();
    EngineChannel.clear();
    info = null;
    depthLog = [];
    notifyListeners();
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
