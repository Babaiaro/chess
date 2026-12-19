// The app's only screen: the board, the controls and the four information tabs.
//
// This file owns the game (the start position plus the list of moves played)
// and decides when the engine should think. It holds no chess rules: after
// every change it asks the Java engine to describe the new position
// (EngineChannel.describe) and draws whatever comes back.
//
// The flow for one move:
//   1. The player taps or drags a piece   -> _onSquare / _tryMove
//   2. The move is added to `moves`        -> _play
//   3. The engine describes the position   -> _refresh
//   4. If it is now the engine's turn, it starts searching -> _drive
//   5. When the search finishes, its best move goes back to step 2.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'appearance_dialog.dart';
import 'board.dart';
import 'engine.dart';
import 'format.dart';
import 'learn.dart';
import 'levels.dart';
import 'online.dart';
import 'panels/common.dart';
import 'panels/eval_panel.dart';
import 'panels/learn_panel.dart';
import 'panels/moves_panel.dart';
import 'panels/search_panel.dart';
import 'panels/tree_panel.dart';
import 'theme.dart';

/// What the app is doing:
/// - play: you against the engine
/// - analyze: you move both sides while the engine analyzes non-stop
/// - watch: the engine plays both sides
/// - self: you play both sides yourself and the engine stays quiet
/// - online: you play a friend on another device, through the engine server's game rooms
enum Mode { play, self, online, analyze, watch }

/// Online games need the engine server, so they exist wherever the app talks to it over HTTP
/// (in a browser or on the desktop), not in the Android app, which runs the engine itself.
final bool onlineAvailable = kIsWeb || defaultTargetPlatform != TargetPlatform.android;

/// The information tabs on the right (or below the board on phones).
enum PanelTab { search, eval, tree, moves }

/// Arrow colours for the engine's candidate moves: orange for its best move,
/// then fading blues for the alternatives.
const _arrowColors = [
  Color(0xE6FFAA00),
  Color(0xBF50A0FF),
  Color(0x8C50A0FF),
  Color(0x6650A0FF),
  Color(0x4D50A0FF),
];

/// The main screen. All of the app's state lives in [_HomePageState].
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// Runs searches and keeps their progress; the screen redraws when it changes.
  final engine = EngineController();

  // ---- The game. The current position is always startFen + moves, so the
  // engine sees the whole history (it needs it to spot repetitions).

  /// Where the game started (the normal start, or a FEN the user loaded).
  String startFen = initialFen;

  /// Moves played so far, in UCI notation like "e2e4" or "e7e8q".
  List<String> moves = [];

  // ---- What the user picked on screen.

  Mode mode = Mode.play;

  /// The colour you play in "Play vs engine" mode.
  int human = white;

  /// True when Black is shown at the bottom of the board.
  bool flipped = false;

  /// The square of the piece you picked up (rank * 8 + file), or -1 for none.
  int selected = -1;
  PanelTab tab = PanelTab.search;

  /// The open Learn tab (a [LearnGroup.id]), shown instead of [tab]; null for none.
  String? learnId;

  /// The Learn tabs' content, loaded from assets/learn.json.
  List<LearnGroup> learn = [];

  /// Difficulty in "Play vs engine" mode (see levels.dart).
  int levelId = defaultLevel;

  /// Which evaluation heatmap is painted on the board, if any.
  HeatMode heatMode = HeatMode.none;

  /// Draw the engine's candidate moves as arrows.
  bool showThoughts = true;

  // ---- Search settings (the sliders).

  /// How long the engine may think per move, in milliseconds.
  int timeMs = 2000;

  /// Deepest search allowed, in half-moves. Lower = weaker engine.
  int maxDepth = 20;

  /// How many candidate lines to look for (each extra line costs another search).
  int multiPV = 3;

  /// Engine-vs-engine games can be paused between moves.
  bool watchPaused = false;

  /// The engine's description of the current position. Null until the first one arrives.
  GameState? game;

  /// True while the engine is describing a new position (input is blocked meanwhile).
  bool updating = true;

  /// Counts describe requests, so a slow answer about an old position can be ignored.
  int _describeSeq = 0;

  /// In engine-vs-engine mode, a short pause before each move so you can follow the game.
  Timer? _watchTimer;

  // ---- Online games (Mode.online).

  /// Your seat in an online game; null before you create or join one.
  OnlineGame? online;

  /// The online room as the server last described it.
  OnlineState? onlineState;
  StreamSubscription<OnlineState>? _onlineSub;

  /// The colour asked for when creating a game: "random", "white" or "black".
  String onlineColor = 'random';

  /// The time control picked for a new online game (an index into [timeControls]).
  int onlineTime = 4; // 10 min rapid

  /// Redraws the clocks while one of them is running.
  Timer? _clockTicker;

  /// True while a create or join request is on its way.
  bool onlineBusy = false;
  final _joinCode = TextEditingController();

  @override
  void initState() {
    super.initState();
    engine.addListener(_onEngine);
    _refresh();
    loadLearn().then((l) {
      if (mounted) setState(() => learn = l);
    });
    // An invite link (…/?room=K7QXM) opens the app straight into that game.
    final invited = kIsWeb ? Uri.base.queryParameters['room'] : null;
    if (invited != null && invited.isNotEmpty) {
      mode = Mode.online;
      _joinCode.text = invited;
      WidgetsBinding.instance.addPostFrameCallback((_) => _joinOnline());
    }
  }

  @override
  void dispose() {
    _watchTimer?.cancel();
    _onlineSub?.cancel();
    _clockTicker?.cancel();
    online?.close();
    _joinCode.dispose();
    engine.removeListener(_onEngine);
    engine.stop();
    engine.dispose();
    super.dispose();
  }

  /// Called whenever the engine reports progress: just redraw.
  void _onEngine() {
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- position

  /// Asks the engine to describe startFen + moves, then lets the engine move if it's its turn.
  Future<void> _refresh() async {
    final seq = ++_describeSeq;
    // Callers have just called setState (or we are in initState), so no setState here.
    updating = true;
    try {
      final g = await EngineChannel.describe(startFen, List.of(moves));
      if (!mounted || seq != _describeSeq) return;
      setState(() {
        game = g;
        updating = false;
      });
      _drive();
    } catch (e) {
      if (!mounted || seq != _describeSeq) return;
      setState(() => updating = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Engine error: $e')));
    }
  }

  /// Adds a move (from you or the engine) to the game, then updates the position.
  void _play(String uci) {
    final ply = moves.length;
    setState(() {
      moves = [...moves, uci];
      selected = -1;
    });
    _refresh();
    // Online, the server has the final say: if it refuses the move, go back to its game.
    final o = online;
    if (mode == Mode.online && o != null) {
      o.move(uci, ply).catchError((Object e) {
        if (!mounted || online != o) return;
        _snack('Move not accepted: $e');
        final s = onlineState;
        if (s != null) _syncOnline(s, force: true);
      });
    }
  }

  /// Starts or stops the engine to suit the current position and mode.
  void _drive() {
    _watchTimer?.cancel();
    _watchTimer = null;
    final g = game;
    if (g == null) return;
    if (g.over) {
      engine.stop();
      return;
    }
    EngineSearch req(int ms) => EngineSearch(
          fen: startFen,
          moves: List.of(moves),
          side: g.side,
          maxDepth: maxDepth,
          timeMs: ms,
          multiPV: multiPV,
        );
    // When the engine finishes thinking, it plays the move it found.
    void onBest(String? best, SearchInfo? info) {
      if (best != null) _play(best);
    }

    if (mode == Mode.play && g.side != human) {
      // The engine's turn. The chosen level sets how deep it looks and how
      // often it makes a deliberate mistake.
      final level = levelById(levelId);
      engine.start(
        EngineSearch(
          fen: startFen,
          moves: List.of(moves),
          side: g.side,
          maxDepth: level.maxDepth,
          timeMs: level.timeMs,
          multiPV: math.max(level.candidates, multiPV),
        ),
        (best, info) {
          final mv = pickMove(info?.lines ?? const [], level, best);
          if (mv != null) _play(mv);
        },
      );
    } else if (mode == Mode.analyze) {
      // Analyze for up to a minute and never move by itself.
      engine.start(req(60000));
    } else if (mode == Mode.watch && !watchPaused) {
      // Engine vs engine: wait a moment so each move is visible, then think and move.
      engine.stop();
      _watchTimer = Timer(const Duration(milliseconds: 350), () => engine.start(req(timeMs), onBest));
    } else {
      // Your turn (or the game is paused): the engine stays quiet.
      engine.stop();
    }
  }

  // ------------------------------------------------------------- board input

  /// Whether the board accepts your moves right now.
  bool get _humanCanMove {
    final g = game;
    if (g == null || updating || g.over) return false;
    if (mode == Mode.online) {
      final s = onlineState;
      return online != null && s != null && s.bothJoined && s.result.isEmpty && g.side == online!.color;
    }
    return mode == Mode.analyze || mode == Mode.self || (mode == Mode.play && g.side == human);
  }

  /// The legal moves from one square to another. Usually zero or one; four for
  /// a pawn promotion (one per piece it can become).
  List<String> _movesBetween(int from, int to) =>
      game!.legal.where((u) => uciFrom(u) == from && uciTo(u) == to).toList();

  /// Plays from -> to if it is legal (asking which piece for a promotion).
  /// Returns false if it isn't a legal move.
  bool _tryMove(int from, int to) {
    final cands = _movesBetween(from, to);
    if (cands.isEmpty) return false;
    if (cands.length > 1) {
      _askPromotion(cands);
    } else {
      _play(cands.first);
    }
    return true;
  }

  /// A tap on a square: either completes a move with the selected piece, or
  /// selects (or deselects) one of your pieces.
  void _onSquare(int sq) {
    if (!_humanCanMove) return;
    if (selected >= 0 && selected != sq && _tryMove(selected, sq)) return;
    final pc = game!.board[sq];
    setState(() => selected = pc != 0 && pieceColor(pc) == game!.side && sq != selected ? sq : -1);
  }

  /// Shows the "Promote to" dialog (queen, rook, bishop, knight) and plays the choice.
  Future<void> _askPromotion(List<String> cands) async {
    final side = game!.side;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Promote to'),
        content: Wrap(
          alignment: WrapAlignment.center,
          children: [
            for (final type in [5, 4, 3, 2])
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => Navigator.pop(context, cands.firstWhere((u) => uciPromo(u) == type)),
                child: Container(
                  width: 56,
                  height: 56,
                  margin: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.darkSquare,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(child: PieceGlyph(piece: (side << 3) | type, size: 44)),
                ),
              ),
          ],
        ),
      ),
    );
    if (choice != null && mounted) _play(choice);
  }

  // ----------------------------------------------------------------- controls

  /// Starts over from [fen]. Also clears the engine's memory of earlier positions.
  void _newGame([String fen = initialFen]) {
    if (online != null) {
      _snack('Leave the online game first.');
      return;
    }
    engine.reset();
    _watchTimer?.cancel();
    setState(() {
      startFen = fen;
      moves = [];
      selected = -1;
    });
    _refresh();
  }

  /// Takes back the last move. In play mode it also takes back the engine's
  /// reply, so it is your turn again.
  void _undo() {
    engine.stop();
    _watchTimer?.cancel();
    final g = game;
    setState(() {
      selected = -1;
      var n = moves.length - 1;
      if (mode == Mode.play && g != null) {
        // Take back the engine's reply too, so it is your turn again.
        // Side to move after k moves = startSide ^ (k & 1).
        while (n > 0 && (g.startSide ^ (n & 1)) != human) {
          n--;
        }
      }
      moves = moves.sublist(0, math.max(0, n));
    });
    _refresh();
  }

  /// Changes mode. In play mode the board turns so your colour is at the bottom.
  void _switchMode(Mode m) {
    if (m != Mode.online) _leaveOnline();
    setState(() {
      mode = m;
      watchPaused = false;
      if (m == Mode.play) flipped = human == black;
    });
    _drive();
  }

  /// Changes the difficulty. If the engine is thinking, it starts again at the new level.
  void _switchLevel(int id) {
    setState(() => levelId = id);
    _drive();
  }

  /// Learn tabs: sets up an opening (moves from the start) or a position (FEN)
  /// on the board. Puzzles and checkmate drills are played against the engine.
  Future<void> _showLesson(LearnItem item) async {
    final fen = item.fen ?? initialFen;
    _leaveOnline();
    engine.reset();
    _watchTimer?.cancel();
    // Which side is to move in the lesson's start position
    final side = (await EngineChannel.describe(fen, const [])).side;
    if (!mounted) return;
    setState(() {
      startFen = fen;
      moves = List.of(item.moves);
      selected = -1;
      watchPaused = false;
      if (item.play) {
        mode = Mode.play;
        human = side;
        flipped = side == black;
      } else {
        mode = Mode.analyze;
        flipped = false;
      }
    });
    _refresh();
  }

  /// Changes which colour you play, and turns the board to match.
  void _switchHuman(int c) {
    setState(() {
      human = c;
      flipped = c == black;
    });
    _drive();
  }

  /// Pauses or resumes an engine-vs-engine game.
  void _toggleWatchPause() {
    setState(() => watchPaused = !watchPaused);
    _drive();
  }

  /// Restarts analysis of the current position (Analyze mode).
  void _analyzeAgain() {
    final g = game;
    if (g == null) return;
    engine.start(EngineSearch(
      fen: startFen,
      moves: List.of(moves),
      side: g.side,
      maxDepth: maxDepth,
      timeMs: 60000,
      multiPV: multiPV,
    ));
  }

  // ------------------------------------------------------------------- online

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Opens a new room on the server; your friend joins it with the code or link.
  Future<void> _createOnline() => _enterOnline(() => OnlineGame.create(onlineColor, timeControls[onlineTime]));

  /// Joins the room whose code is in the text field.
  Future<void> _joinOnline() async {
    final code = _joinCode.text.trim();
    if (code.isEmpty) return;
    await _enterOnline(() => OnlineGame.join(code));
  }

  Future<void> _enterOnline(Future<OnlineGame> Function() connect) async {
    setState(() => onlineBusy = true);
    try {
      final o = await connect();
      if (!mounted || mode != Mode.online) {
        o.close();
        return;
      }
      engine.reset();
      setState(() {
        online = o;
        onlineState = null;
        flipped = o.color == black;
        startFen = initialFen;
        moves = [];
        selected = -1;
      });
      _onlineSub = o.states.listen(_syncOnline);
      _refresh();
    } catch (e) {
      if (mounted) _snack('$e');
    } finally {
      if (mounted) setState(() => onlineBusy = false);
    }
  }

  /// A new state of the online room: take the server's moves if they differ from ours.
  void _syncOnline(OnlineState s, {bool force = false}) {
    final old = onlineState;
    if (!force && old != null && s.version <= old.version) return; // an older answer arriving late
    final same = s.startFen == startFen && listEquals(s.moves, moves);
    setState(() {
      onlineState = s;
      if (!same) {
        startFen = s.startFen;
        moves = List.of(s.moves);
        selected = -1;
      }
    });
    if (!same) _refresh();
    _tickClocks();
  }

  /// Keeps the clocks redrawing while one is running.
  void _tickClocks() {
    final running = online != null && (onlineState?.clock?.running ?? -1) >= 0;
    if (!running) {
      _clockTicker?.cancel();
      _clockTicker = null;
    } else {
      _clockTicker ??= Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  /// Stops following the online game (your seat stays taken on the server).
  void _leaveOnline() {
    _onlineSub?.cancel();
    _onlineSub = null;
    online?.close();
    _clockTicker?.cancel();
    _clockTicker = null;
    if (online == null && onlineState == null) return;
    setState(() {
      online = null;
      onlineState = null;
    });
  }

  Future<void> _resignOnline() async {
    try {
      await online?.resign();
    } catch (e) {
      if (mounted) _snack('$e');
    }
  }

  Future<void> _copyInvite() async {
    final o = online;
    if (o == null) return;
    await Clipboard.setData(ClipboardData(text: OnlineGame.inviteLink(o.room).toString()));
    if (mounted) _snack('Invite link copied. Send it to your friend.');
  }

  // -------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final g = game;
    return Scaffold(
      body: SafeArea(
        child: g == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(builder: (context, c) {
                // Tablets and large screens: board on the left, tabs on the right,
                // each scrolling on its own. Phones: everything in one scrolling column.
                final wide = c.maxWidth >= 900;
                final header = _header();
                final left = _leftColumn(g);
                final right = _rightPanel(g);
                if (wide) {
                  return Column(children: [
                    Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 6), child: header),
                    Expanded(
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(
                          width: math.min(600.0, c.maxWidth * 0.48),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(20, 6, 12, 20),
                            child: left,
                          ),
                        ),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(12, 6, 20, 20),
                            child: right,
                          ),
                        ),
                      ]),
                    ),
                  ]);
                }
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    header,
                    const SizedBox(height: 10),
                    left,
                    const SizedBox(height: 16),
                    right,
                  ]),
                );
              }),
      ),
    );
  }

  /// The title, the Appearance button and the mode buttons.
  Widget _header() {
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          const Text('Inside the Chess Engine', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Appearance',
            icon: Icon(Icons.palette_outlined, color: AppColors.muted),
            onPressed: () => showAppearanceDialog(context),
          ),
        ]),
        Segmented<Mode>(
          options: [
            (Mode.play, 'Play vs engine'),
            (Mode.self, 'Play vs yourself'),
            if (onlineAvailable) (Mode.online, 'Play online'),
            (Mode.analyze, 'Analyze'),
            (Mode.watch, 'Engine vs engine'),
          ],
          value: mode,
          onChanged: _switchMode,
        ),
      ],
    );
  }

  /// Is the engine's current info about the position on the board? (Right after
  /// a move, the last search's results describe the previous position.)
  bool _infoIsForThisPos(GameState g) =>
      engine.info != null && engine.searchSide == g.side && (engine.thinking || mode == Mode.analyze);

  /// Turn text, evaluation bar, board, buttons and settings.
  Widget _leftColumn(GameState g) {
    final info = engine.info;
    final infoHere = _infoIsForThisPos(g);

    // Arrows from the engine's current thoughts (best line drawn last, on top)
    final arrows = <BoardArrow>[];
    if (showThoughts && info != null && infoHere) {
      for (var i = 0; i < info.lines.length; i++) {
        final l = info.lines[i];
        if (l.pv.isEmpty) continue;
        arrows.insert(
          0,
          BoardArrow(
            from: uciFrom(l.pv.first),
            to: uciTo(l.pv.first),
            color: _arrowColors[math.min(i, _arrowColors.length - 1)],
            width: i == 0 ? 0.2 : 0.13,
            label: info.lines.length > 1 ? formatScore(l.score, l.mate, engine.searchSide) : null,
          ),
        );
      }
    }

    // Piece-square values are stored from White's view; show each piece from its owner's view
    int ownerSign(int i) => pieceColor(g.board[i]) == white ? 1 : -1;
    List<double>? heat;
    List<String?>? heatLabels;
    switch (heatMode) {
      case HeatMode.pst:
        heat = [for (var i = 0; i < 64; i++) ownerSign(i) * g.eval.squares[i] / 50];
        heatLabels = [
          for (var i = 0; i < 64; i++)
            g.board[i] != 0 && g.eval.squares[i] != 0 ? '${ownerSign(i) * g.eval.squares[i]}' : null
        ];
      case HeatMode.control:
        heat = [for (final d in g.control) d / 3];
        heatLabels = [for (final d in g.control) d != 0 ? (d > 0 ? '+$d' : '$d') : null];
      case HeatMode.none:
        break;
    }

    // Eval bar: engine score if we have one for this position, else static eval
    final top = info != null && infoHere && info.lines.isNotEmpty ? info.lines.first : null;
    final barScore = top != null
        ? whiteScore(top.score, top.mate, engine.searchSide)
        : (g.eval.total / 100).clamp(-10, 10).toDouble();
    final barLabel = top != null ? formatScore(top.score, top.mate, engine.searchSide) : fmtPawns(g.eval.total);
    // tanh squeezes any score into the bar: +1 pawn fills about 62% white,
    // +4 pawns about 88%, and it never quite reaches the ends.
    final whitePct = 50 + _tanh(barScore / 4) * 50;

    final last = moves.isEmpty ? null : (uciFrom(moves.last), uciTo(moves.last));

    final turnText = mode == Mode.online
        ? _onlineTurnText(g)
        : g.over
        ? g.status
        : mode == Mode.watch
            ? '${g.side == white ? 'White' : 'Black'} (engine) to move${watchPaused ? ', paused' : ''}'
            : mode == Mode.play && g.side != human
                ? 'Engine is thinking…'
                : '${g.side == white ? 'White' : 'Black'} to move${g.inCheck ? ', in check' : ''}';

    // Squares the selected piece can move to (shown as dots and rings)
    final targets = selected >= 0
        ? {for (final u in g.legal) if (uciFrom(u) == selected) uciTo(u)}
        : <int>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          turnText,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: g.over ? AppColors.accent : AppColors.text,
          ),
        ),
        const SizedBox(height: 8),
        // Online games with a clock: the player at the top of the board has their clock above it.
        if (_clockFor(flipped ? white : black) case final top?) ...[top, const SizedBox(height: 6)],
        // The board fills the width (up to 640 px), with the eval bar beside it.
        LayoutBuilder(builder: (context, c) {
          final boardSize = math.min(c.maxWidth - 24, 640.0);
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _EvalBar(height: boardSize, whitePct: whitePct, label: barLabel, whiteAhead: barScore >= 0),
              const SizedBox(width: 6),
              SizedBox(
                width: boardSize,
                height: boardSize,
                child: ChessBoard(
                  board: g.board,
                  side: g.side,
                  flipped: flipped,
                  selected: selected,
                  targets: targets,
                  lastMove: last,
                  checkSquare: g.checkSquare,
                  arrows: arrows,
                  heat: heat,
                  heatLabels: heatLabels,
                  interactive: _humanCanMove,
                  onSquare: _onSquare,
                  onDragStart: (sq) {
                    if (_humanCanMove) setState(() => selected = sq);
                  },
                  onDrop: (from, to) {
                    if (!_humanCanMove || !_tryMove(from, to)) setState(() => selected = -1);
                  },
                ),
              ),
            ],
          );
        }),
        if (_clockFor(flipped ? black : white) case final bottom?) ...[const SizedBox(height: 6), bottom],
        const SizedBox(height: 12),
        _controls(g),
        const SizedBox(height: 12),
        _settings(),
      ],
    );
  }

  /// The clock of [color] in an online game, or null when there is no clock to show.
  Widget? _clockFor(int color) {
    final o = online;
    final clock = onlineState?.clock;
    if (mode != Mode.online || o == null || clock == null) return null;
    final name = color == white ? 'White' : 'Black';
    return Padding(
      padding: const EdgeInsets.only(left: 24), // line up with the board, past the eval bar
      child: _ChessClock(
        label: color == o.color ? '$name (you)' : '$name (friend)',
        ms: clock.msLeft(color),
        running: clock.running == color,
        timeControl: clock.label,
      ),
    );
  }

  /// The line above the board in an online game.
  String _onlineTurnText(GameState g) {
    final o = online;
    final s = onlineState;
    if (o == null) return 'Create a game, or join your friend\'s with their code';
    if (s == null) return 'Connecting…';
    if (s.result.isNotEmpty) return s.result;
    if (g.over) return g.status;
    if (!s.bothJoined) return 'Waiting for your friend to join game ${o.room}…';
    final you = o.color == white ? 'White' : 'Black';
    return g.side == o.color
        ? 'Your move ($you)${g.inCheck ? ', in check' : ''}'
        : 'Your friend is thinking…';
  }

  /// Hyperbolic tangent (dart:math doesn't have one).
  static double _tanh(double x) {
    final e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }

  /// The buttons under the board. Which ones appear depends on the mode.
  Widget _controls(GameState g) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (mode == Mode.online) ..._onlineControls(),
        if (mode != Mode.online) ...[
          OutlinedButton(onPressed: () => _newGame(startFen), child: const Text('Restart')),
          OutlinedButton(onPressed: () => _newGame(), child: const Text('New game')),
          OutlinedButton(onPressed: moves.isEmpty ? null : _undo, child: const Text('Undo')),
        ],
        OutlinedButton(onPressed: () => setState(() => flipped = !flipped), child: const Text('Flip board')),
        if (mode == Mode.play)
          DropdownButton<int>(
            value: human,
            items: const [
              DropdownMenuItem(value: white, child: Text('I play White')),
              DropdownMenuItem(value: black, child: Text('I play Black')),
            ],
            onChanged: (v) {
              if (v != null) _switchHuman(v);
            },
          ),
        if (mode == Mode.play)
          Tooltip(
            message: levelById(levelId).about,
            child: DropdownButton<int>(
              value: levelId,
              items: [
                for (final l in levels) DropdownMenuItem(value: l.id, child: Text('Level ${l.id}: ${l.name}')),
              ],
              onChanged: (v) {
                if (v != null) _switchLevel(v);
              },
            ),
          ),
        if (mode == Mode.watch)
          OutlinedButton(onPressed: _toggleWatchPause, child: Text(watchPaused ? 'Resume' : 'Pause')),
        // Always shown in watch mode (just disabled when idle), so the button row never jumps between moves
        if (mode == Mode.watch)
          OutlinedButton(onPressed: engine.thinking ? engine.stop : null, child: const Text('Stop engine')),
        if (mode == Mode.analyze)
          OutlinedButton(
            onPressed: g.over ? null : (engine.thinking ? engine.stop : _analyzeAgain),
            child: Text(engine.thinking ? 'Stop engine' : 'Analyze again'),
          ),
      ],
    );
  }

  /// Online: create or join a game; once in one, its code, the invite link and resign.
  List<Widget> _onlineControls() {
    final o = online;
    final s = onlineState;
    if (o == null) {
      return [
        DropdownButton<int>(
          value: onlineTime,
          items: [
            for (var i = 0; i < timeControls.length; i++)
              DropdownMenuItem(value: i, child: Text(timeControls[i].label)),
          ],
          onChanged: onlineBusy ? null : (v) => setState(() => onlineTime = v ?? onlineTime),
        ),
        DropdownButton<String>(
          value: onlineColor,
          items: const [
            DropdownMenuItem(value: 'random', child: Text('Random colour')),
            DropdownMenuItem(value: 'white', child: Text('I play White')),
            DropdownMenuItem(value: 'black', child: Text('I play Black')),
          ],
          onChanged: onlineBusy ? null : (v) => setState(() => onlineColor = v ?? onlineColor),
        ),
        FilledButton(onPressed: onlineBusy ? null : _createOnline, child: const Text('Create game')),
        SizedBox(
          width: 130,
          child: TextField(
            controller: _joinCode,
            enabled: !onlineBusy,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(hintText: 'Game code', isDense: true),
            onSubmitted: (_) => _joinOnline(),
          ),
        ),
        OutlinedButton(onPressed: onlineBusy ? null : _joinOnline, child: const Text('Join')),
      ];
    }
    return [
      Tooltip(
        message: 'Your friend types this code under Play online, or opens the invite link',
        child: SelectableText('Game ${o.room}', style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      if (kIsWeb) FilledButton(onPressed: _copyInvite, child: const Text('Copy invite link')),
      OutlinedButton(
        onPressed: s != null && s.bothJoined && s.result.isEmpty ? _resignOnline : null,
        child: const Text('Resign'),
      ),
      OutlinedButton(onPressed: _leaveOnline, child: const Text('Leave')),
    ];
  }

  /// The sliders for think time, depth and number of lines.
  Widget _settings() {
    Widget slider(String label, String value, double v, double min, double max, int? divisions,
            ValueChanged<double> onChanged) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '$label  ', style: mutedStyle),
            TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w700)),
          ])),
          Slider(value: v, min: min, max: max, divisions: divisions, onChanged: onChanged),
        ]);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.panel,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          slider('Think time', '${(timeMs / 1000).toStringAsFixed(1)}s', timeMs.toDouble(), 200, 10000, 98,
              (v) => setState(() => timeMs = (v / 100).round() * 100)),
          slider('Max depth', '$maxDepth', maxDepth.toDouble(), 1, 30, 29,
              (v) => setState(() => maxDepth = v.round())),
          slider('Lines shown', '$multiPV', multiPV.toDouble(), 1, 5, 4,
              (v) => setState(() => multiPV = v.round())),
          CheckboxListTile(
            value: showThoughts,
            onChanged: (v) => setState(() => showThoughts = v ?? true),
            title: const Text("Show the engine's thoughts as arrows", style: TextStyle(fontSize: 14)),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
          Text(
            'Lower max depth = weaker engine. More lines = slower search (each extra line is a separate search). '
            'In Play vs engine, the level sets how deep and how long the engine thinks.',
            style: hintStyle,
          ),
        ],
      ),
    );
  }

  /// The tab buttons and the selected tab's contents.
  Widget _rightPanel(GameState g) {
    final info = engine.info;
    final group = learn.where((l) => l.id == learnId).firstOrNull;
    final Widget body = group != null
        ? LearnPanel(group: group, onShow: _showLesson)
        : switch (tab) {
      PanelTab.search => SearchPanel(
          info: _infoIsForThisPos(g) || !engine.thinking ? info : null,
          depthLog: engine.depthLog,
          thinking: engine.thinking,
          side: engine.searchSide,
          fullmove: g.fullmove,
        ),
      PanelTab.eval => EvalPanel(
          ev: g.eval,
          heatMode: heatMode,
          onHeatMode: (m) => setState(() => heatMode = m),
        ),
      PanelTab.tree => TreePanel(startFen: startFen, moves: List.of(moves), fen: g.fen),
      PanelTab.moves => MovesPanel(game: g, onLoadFen: _newGame),
          };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.panel,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segmented<PanelTab?>(
            options: const [
              (PanelTab.search, 'Search'),
              (PanelTab.eval, 'Evaluation'),
              (PanelTab.tree, 'Search tree'),
              (PanelTab.moves, 'Moves & FEN'),
            ],
            value: group == null ? tab : null,
            onChanged: (t) => setState(() {
              tab = t ?? tab;
              learnId = null;
            }),
          ),
          if (learn.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 7, right: 8),
                child: Text('Learn', style: TextStyle(color: AppColors.muted, fontSize: 13, fontWeight: FontWeight.w600)),
              ),
              Expanded(
                child: Segmented<String?>(
                  options: [for (final l in learn) (l.id, l.tab)],
                  value: group?.id,
                  onChanged: (id) => setState(() => learnId = id),
                ),
              ),
            ]),
          ],
          const SizedBox(height: 14),
          body,
          const SizedBox(height: 16),
          Text(
            'Engine (Java): 0x88 board · alpha-beta with iterative deepening, PVS, transposition table, '
            'null-move pruning, late move reductions, quiescence search · tapered evaluation.',
            style: TextStyle(color: AppColors.muted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}

/// One player's clock: their name and the time they have left, lit up while it runs.
class _ChessClock extends StatelessWidget {
  const _ChessClock({required this.label, required this.ms, required this.running, required this.timeControl});

  final String label;
  final int ms;
  final bool running;
  final String timeControl;

  /// "4:59" normally, "0:09.4" in the last 20 seconds.
  static String format(int ms) {
    final m = ms ~/ 60000;
    final sec = (ms % 60000) ~/ 1000;
    final base = '$m:${sec.toString().padLeft(2, '0')}';
    return ms < 20000 ? '$base.${(ms % 1000) ~/ 100}' : base;
  }

  @override
  Widget build(BuildContext context) {
    final low = ms < 20000;
    final Color bg = running ? (low ? const Color(0xFFB3261E) : AppColors.accent) : AppColors.panel;
    final Color fg = running ? const Color(0xFF101418) : (ms == 0 ? const Color(0xFFE57373) : AppColors.text);
    return Row(children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(width: 8),
      Text(timeControl, style: TextStyle(color: AppColors.muted, fontSize: 12)),
      const Spacer(),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: AppColors.line),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          format(ms),
          style: TextStyle(
            color: fg,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ]);
  }
}

/// The vertical bar next to the board: the white part grows as White's
/// position gets better. Shows the engine's score when it has one for this
/// position, otherwise the static evaluation.
class _EvalBar extends StatelessWidget {
  const _EvalBar({required this.height, required this.whitePct, required this.label, required this.whiteAhead});

  final double height;
  final double whitePct;
  final String label;
  final bool whiteAhead;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: "Evaluation (White's view)",
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          width: 18,
          height: height,
          child: Stack(children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xFFF0F0F0))),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 300),
              left: 0,
              right: 0,
              top: 0,
              height: height * (100 - whitePct) / 100,
              child: const ColoredBox(color: Color(0xFF303030)),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: whiteAhead ? null : 4,
              bottom: whiteAhead ? 4 : null,
              child: Text(
                label.replaceAll('+', ''),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w700,
                  color: whiteAhead ? const Color(0xFF303030) : const Color(0xFFF0F0F0),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
