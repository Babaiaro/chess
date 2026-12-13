import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine.dart';
import '../theme.dart';
import 'common.dart';

/// Interesting positions to try, as (button label, FEN).
const presets = [
  ('Mate in 2', '7k/8/8/8/8/8/R7/1R4K1 w - - 0 1'),
  ('Win the queen', 'rnb1kbnr/pppp1ppp/8/4p1q1/4P3/3P4/PPP2PPP/RNBQKBNR w KQkq - 1 3'),
  ('Busy middlegame', 'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1'),
  ('Pawn race', '8/5k2/8/1P6/8/8/6p1/1K6 w - - 0 1'),
];

/// The "Moves & FEN" tab: the game's moves, the position as a FEN string to
/// copy, a box to load any FEN, and preset positions.
class MovesPanel extends StatefulWidget {
  const MovesPanel({super.key, required this.game, required this.onLoadFen});

  final GameState game;

  /// Starts a new game from this FEN (already validated).
  final ValueChanged<String> onLoadFen;

  @override
  State<MovesPanel> createState() => _MovesPanelState();
}

class _MovesPanelState extends State<MovesPanel> {
  final _fenInput = TextEditingController();
  String _fenError = '';

  @override
  void dispose() {
    _fenInput.dispose();
    super.dispose();
  }

  /// Checks the typed FEN with the engine; loads it if valid, otherwise shows why not.
  Future<void> _load() async {
    final fen = _fenInput.text.trim();
    final error = await EngineChannel.validateFen(fen);
    if (!mounted) return;
    if (error != null) {
      setState(() => _fenError = error);
      return;
    }
    setState(() => _fenError = '');
    widget.onLoadFen(fen);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.game;
    // Build "1. e4 e5 2. Nf3 ..." with muted move numbers. A game that starts
    // with Black to move begins with "1… e5".
    final spans = <InlineSpan>[];
    for (var i = 0; i < g.san.length; i++) {
      final ply = i + (g.startSide == black ? 1 : 0);
      final num = g.startFullmove + ply ~/ 2;
      if (ply % 2 == 0) {
        spans.add(TextSpan(text: '$num. ', style: const TextStyle(color: AppColors.muted)));
      } else if (i == 0) {
        spans.add(TextSpan(text: '$num… ', style: const TextStyle(color: AppColors.muted)));
      }
      spans.add(TextSpan(text: '${g.san[i]}  ', style: const TextStyle(fontWeight: FontWeight.w600)));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Moves', style: headingStyle),
        const SizedBox(height: 6),
        if (g.san.isEmpty)
          const Text('No moves yet.', style: mutedStyle)
        else
          Text.rich(TextSpan(children: spans), style: const TextStyle(height: 1.6)),
        const SectionTitle('Position (FEN)'),
        const Text(
          'FEN is a one-line text description of a chess position. Paste one to set up any position.',
          style: hintStyle,
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: SelectableText(g.fen, style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
          ),
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: g.fen));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('FEN copied')));
            },
            child: const Text('Copy'),
          ),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _fenInput,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
              decoration: const InputDecoration(
                hintText: 'Paste a FEN to load…',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _load(),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: _load, child: const Text('Load')),
        ]),
        if (_fenError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_fenError, style: const TextStyle(color: AppColors.neg)),
          ),
        const SectionTitle('Try these'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (name, fen) in presets)
              OutlinedButton(onPressed: () => widget.onLoadFen(fen), child: Text(name)),
          ],
        ),
      ],
    );
  }
}
