import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'board.dart';
import 'engine.dart';
import 'format.dart';
import 'panels/common.dart';
import 'panels/eval_panel.dart';
import 'panels/moves_panel.dart';
import 'panels/search_panel.dart';
import 'panels/tree_panel.dart';
import 'theme.dart';

enum Mode { play, analyze, watch }

enum PanelTab { search, eval, tree, moves }

const _arrowColors = [
  Color(0xE6FFAA00),
  Color(0xBF50A0FF),
  Color(0x8C50A0FF),
  Color(0x6650A0FF),
  Color(0x4D50A0FF),
];

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final engine = EngineController();

  String startFen = initialFen;
  List<String> moves = [];
  Mode mode = Mode.play;
  int human = white;
  bool flipped = false;
  int selected = -1;
  PanelTab tab = PanelTab.search;
  HeatMode heatMode = HeatMode.none;
  bool showThoughts = true;
  int timeMs = 2000;
  int maxDepth = 20;
  int multiPV = 3;
  bool watchPaused = false;

  /// The engine's description of the current position. Null until the first one arrives.
  GameState? game;

  /// True while the engine is describing a new position (input is blocked meanwhile).
  bool updating = true;
  int _describeSeq = 0;
  Timer? _watchTimer;


  @override
  void initState() {
    super.initState();
    engine.addListener(_onEngine);
    _refresh();
  }

  @override
  void dispose() {
    _watchTimer?.cancel();
    engine.removeListener(_onEngine);
    engine.stop();
    engine.dispose();
    super.dispose();
  }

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

  void _play(String uci) {
    setState(() {
      moves = [...moves, uci];
      selected = -1;
    });
    _refresh();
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
    void onBest(String? best) {
      if (best != null) _play(best);
    }

    if (mode == Mode.play && g.side != human) {
      engine.start(req(timeMs), onBest);
    } else if (mode == Mode.analyze) {
      engine.start(req(60000));
    } else if (mode == Mode.watch && !watchPaused) {
      engine.stop();
      _watchTimer = Timer(const Duration(milliseconds: 350), () => engine.start(req(timeMs), onBest));
    } else {
      engine.stop();
    }
  }

  // ------------------------------------------------------------- board input

  bool get _humanCanMove {
    final g = game;
    if (g == null || updating || g.over) return false;
    return mode == Mode.analyze || (mode == Mode.play && g.side == human);
  }

  List<String> _movesBetween(int from, int to) =>
      game!.legal.where((u) => uciFrom(u) == from && uciTo(u) == to).toList();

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

  void _onSquare(int sq) {
    if (!_humanCanMove) return;
    if (selected >= 0 && selected != sq && _tryMove(selected, sq)) return;
    final pc = game!.board[sq];
    setState(() => selected = pc != 0 && pieceColor(pc) == game!.side && sq != selected ? sq : -1);
  }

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

  void _newGame([String fen = initialFen]) {
    engine.reset();
    _watchTimer?.cancel();
    setState(() {
      startFen = fen;
      moves = [];
      selected = -1;
    });
    _refresh();
  }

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

  void _switchMode(Mode m) {
    setState(() {
      mode = m;
      watchPaused = false;
      if (m == Mode.play) flipped = human == black;
    });
    _drive();
  }

  void _switchHuman(int c) {
    setState(() {
      human = c;
      flipped = c == black;
    });
    _drive();
  }

  void _toggleWatchPause() {
    setState(() => watchPaused = !watchPaused);
    _drive();
  }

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

  // -------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final g = game;
    return Scaffold(
      body: SafeArea(
        child: g == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(builder: (context, c) {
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

  Widget _header() {
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        const Text('Inside the Chess Engine', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        Segmented<Mode>(
          options: const [
            (Mode.play, 'Play vs engine'),
            (Mode.analyze, 'Analyze'),
            (Mode.watch, 'Engine vs engine'),
          ],
          value: mode,
          onChanged: _switchMode,
        ),
      ],
    );
  }

  /// Is the engine's current info about the position on the board?
  bool _infoIsForThisPos(GameState g) =>
      engine.info != null && engine.searchSide == g.side && (engine.thinking || mode == Mode.analyze);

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
    final whitePct = 50 + _tanh(barScore / 4) * 50;

    final last = moves.isEmpty ? null : (uciFrom(moves.last), uciTo(moves.last));

    final turnText = g.over
        ? g.status
        : mode == Mode.watch
            ? '${g.side == white ? 'White' : 'Black'} (engine) to move${watchPaused ? ', paused' : ''}'
            : mode == Mode.play && g.side != human
                ? 'Engine is thinking…'
                : '${g.side == white ? 'White' : 'Black'} to move${g.inCheck ? ', in check' : ''}';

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
        const SizedBox(height: 12),
        _controls(g),
        const SizedBox(height: 12),
        _settings(),
      ],
    );
  }

  static double _tanh(double x) {
    final e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }

  Widget _controls(GameState g) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton(onPressed: () => _newGame(startFen), child: const Text('Restart')),
        OutlinedButton(onPressed: () => _newGame(), child: const Text('New game')),
        OutlinedButton(onPressed: moves.isEmpty ? null : _undo, child: const Text('Undo')),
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
          const Text(
            'Lower max depth = weaker engine. More lines = slower search (each extra line is a separate search).',
            style: hintStyle,
          ),
        ],
      ),
    );
  }

  Widget _rightPanel(GameState g) {
    final info = engine.info;
    final Widget body = switch (tab) {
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
          Segmented<PanelTab>(
            options: const [
              (PanelTab.search, 'Search'),
              (PanelTab.eval, 'Evaluation'),
              (PanelTab.tree, 'Search tree'),
              (PanelTab.moves, 'Moves & FEN'),
            ],
            value: tab,
            onChanged: (t) => setState(() => tab = t),
          ),
          const SizedBox(height: 14),
          body,
          const SizedBox(height: 16),
          const Text(
            'Engine (Java): 0x88 board · alpha-beta with iterative deepening, PVS, transposition table, '
            'null-move pruning, late move reductions, quiescence search · tapered evaluation.',
            style: TextStyle(color: AppColors.muted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}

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
