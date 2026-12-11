// One lesson: a board, the current step's question, and feedback.
//
// For each step you play a move on the board. A wrong move is not played:
// you're told to try again. The right move is played, the explanation appears,
// and the opponent's scripted reply follows. The Java engine checks the moves
// are legal and spots checkmate, exactly as in the main screen.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../board.dart';
import '../engine.dart';
import '../theme.dart';
import 'lessons.dart';

/// Where the current step is at.
enum _Phase {
  /// Waiting for you to find the move.
  ask,

  /// You found it; the explanation is showing (and the reply may be on its way).
  solved,

  /// Every step is done.
  finished,
}

class LessonPage extends StatefulWidget {
  const LessonPage({super.key, required this.lesson});

  final Lesson lesson;

  @override
  State<LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<LessonPage> {
  Lesson get lesson => widget.lesson;
  LessonStep get step => lesson.steps[stepIndex];

  int stepIndex = 0;

  /// The current position is fen + moves, as in the main screen.
  String fen = initialFen;
  List<String> moves = [];

  /// The engine's description of that position.
  GameState? game;

  /// The colour you play in this lesson (the side to move at its start).
  int player = white;

  _Phase phase = _Phase.ask;

  /// True while the engine is describing a position or the reply is pending.
  bool busy = true;

  int selected = -1;

  /// 0 = no hint, 1 = the piece to move is highlighted, 2 = the move is drawn as an arrow.
  int hint = 0;

  /// Shown under the prompt: "Not quite", or the explanation once solved.
  String? feedback;
  bool feedbackIsError = false;

  Timer? _replyTimer;

  /// Counts position requests, so an answer about an old position (after
  /// "Start over") is ignored.
  int _seq = 0;

  /// Bumped by "Start over", so a pending reply from before it is dropped.
  int _run = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startLesson());
  }

  @override
  void dispose() {
    _replyTimer?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------------ flow

  void _startLesson() {
    _replyTimer?.cancel();
    _seq++;
    _run++;
    stepIndex = 0;
    fen = lesson.fen ?? initialFen;
    moves = List.of(lesson.setup);
    _startStep(first: true);
  }

  Future<void> _startStep({bool first = false}) async {
    final f = step.fen;
    setState(() {
      if (f != null) {
        fen = f;
        moves = [];
      }
      phase = _Phase.ask;
      selected = -1;
      hint = 0;
      feedback = null;
      feedbackIsError = false;
    });
    await _describe();
    if (first && game != null && mounted) setState(() => player = game!.side);
  }

  /// Asks the engine about fen + moves.
  Future<void> _describe() async {
    final seq = ++_seq;
    setState(() => busy = true);
    try {
      final g = await EngineChannel.describe(fen, List.of(moves));
      if (!mounted || seq != _seq) return;
      setState(() {
        game = g;
        busy = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Engine error: $e')));
    }
  }

  /// You played [uci] (already known to be legal). Right moves are played; wrong ones aren't.
  Future<void> _answer(String uci) async {
    final run = _run;
    var right = step.accepts(uci);
    if (!right && step.mate) {
      // Any checkmate counts. Ask the engine whether this one is.
      final seq = _seq;
      setState(() => busy = true);
      final after = await EngineChannel.describe(fen, [...moves, uci]);
      if (!mounted || seq != _seq) return;
      right = after.status.startsWith('Checkmate');
    }
    if (!right) {
      setState(() {
        busy = false;
        selected = -1;
        feedback = 'Not quite. Try again, or tap Hint.';
        feedbackIsError = true;
      });
      return;
    }

    setState(() {
      moves = [...moves, uci];
      selected = -1;
      phase = _Phase.solved;
      feedback = step.explain;
      feedbackIsError = false;
    });
    await _describe();

    final reply = step.reply;
    if (reply != null && mounted && run == _run) {
      // A short pause, so you see your move before the answer arrives.
      setState(() => busy = true);
      _replyTimer = Timer(const Duration(milliseconds: 700), () {
        if (!mounted || run != _run) return;
        setState(() => moves = [...moves, reply]);
        _describe();
      });
    }
  }

  void _next() {
    if (stepIndex + 1 < lesson.steps.length) {
      stepIndex++;
      _startStep();
    } else {
      LessonProgress.instance.markDone(lesson.id);
      setState(() => phase = _Phase.finished);
    }
  }

  // ------------------------------------------------------------- board input

  bool get _canMove => phase == _Phase.ask && !busy && game != null && game!.side == player;

  /// Plays from -> to if it's legal. For a promotion, picks the piece the
  /// lesson asks for (or a queen).
  bool _tryMove(int from, int to) {
    final cands = game!.legal.where((u) => uciFrom(u) == from && uciTo(u) == to).toList();
    if (cands.isEmpty) return false;
    final uci = cands.firstWhere(step.accepts, orElse: () => cands.firstWhere((u) => uciPromo(u) == 5, orElse: () => cands.first));
    _answer(uci);
    return true;
  }

  void _onSquare(int sq) {
    if (!_canMove) return;
    if (selected >= 0 && selected != sq && _tryMove(selected, sq)) return;
    final pc = game!.board[sq];
    setState(() => selected = pc != 0 && pieceColor(pc) == game!.side && sq != selected ? sq : -1);
  }

  // -------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(lesson.title), backgroundColor: AppColors.bg),
      body: SafeArea(
        child: game == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(builder: (context, c) {
                final wide = c.maxWidth >= 900;
                if (wide) {
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _board(math.min(600.0, c.maxHeight - 40)),
                      const SizedBox(width: 24),
                      Expanded(child: SingleChildScrollView(child: _sidePanel())),
                    ]),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    Center(child: _board(math.min(c.maxWidth - 32, 560.0))),
                    const SizedBox(height: 14),
                    _sidePanel(),
                  ],
                );
              }),
      ),
    );
  }

  Widget _board(double size) {
    final g = game!;
    final from = uciFrom(step.move);
    final targets = selected >= 0 ? {for (final u in g.legal) if (uciFrom(u) == selected) uciTo(u)} : <int>{};
    final showHint = phase == _Phase.ask;
    return SizedBox(
      width: size,
      height: size,
      child: ChessBoard(
        board: g.board,
        side: g.side,
        flipped: player == black,
        // Hint 1 highlights the piece to move, unless you've picked up another one.
        selected: selected >= 0 ? selected : (showHint && hint >= 1 ? from : -1),
        targets: targets,
        lastMove: moves.isEmpty ? null : (uciFrom(moves.last), uciTo(moves.last)),
        checkSquare: g.checkSquare,
        arrows: [
          if (showHint && hint >= 2)
            BoardArrow(from: from, to: uciTo(step.move), color: const Color(0xE6FFAA00), width: 0.2),
        ],
        interactive: _canMove,
        onSquare: _onSquare,
        onDragStart: (sq) {
          if (_canMove) setState(() => selected = sq);
        },
        onDrop: (from, to) {
          if (!_canMove || !_tryMove(from, to)) setState(() => selected = -1);
        },
      ),
    );
  }

  Widget _sidePanel() {
    final total = lesson.steps.length;
    final finished = phase == _Phase.finished;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.panel,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Progress through the steps
        Row(children: [
          Text(finished ? 'Done' : 'Step ${stepIndex + 1} of $total', style: mutedStyle),
          const SizedBox(width: 12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: finished ? 1 : (stepIndex + (phase == _Phase.solved ? 1 : 0)) / total,
                minHeight: 6,
                backgroundColor: AppColors.line,
                color: AppColors.pos,
              ),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        if (lesson.game case final g?) ...[
          Text('${g.white} vs ${g.black}', style: headingStyle),
          Text('${g.event}, ${g.year}', style: mutedStyle),
          const SizedBox(height: 12),
        ],
        if (finished) ...[
          const Text('Lesson complete', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.pos)),
          const SizedBox(height: 6),
          Text(lesson.summary, style: hintStyle),
        ] else ...[
          Text(
            '${player == white ? 'White' : 'Black'} to play',
            style: const TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(step.prompt, style: const TextStyle(fontSize: 16, height: 1.4, fontWeight: FontWeight.w600)),
          if (feedback != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (feedbackIsError ? AppColors.neg : AppColors.pos).withAlpha(30),
                border: Border.all(color: (feedbackIsError ? AppColors.neg : AppColors.pos).withAlpha(120)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(feedback!, style: const TextStyle(fontSize: 14, height: 1.45)),
            ),
          ],
        ],
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (phase == _Phase.ask)
            OutlinedButton(
              onPressed: hint < 2 ? () => setState(() => hint++) : null,
              child: Text(hint == 0 ? 'Hint' : (hint == 1 ? 'Show the move' : 'Shown')),
            ),
          if (phase == _Phase.solved)
            FilledButton(
              onPressed: busy ? null : _next,
              child: Text(stepIndex + 1 < total ? 'Next' : 'Finish'),
            ),
          if (finished)
            FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to lessons')),
          OutlinedButton(onPressed: _startLesson, child: const Text('Start over')),
        ]),
      ]),
    );
  }
}
