import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../engine.dart';
import '../format.dart';
import '../theme.dart';
import 'common.dart';

const _mate = 100000;
const _infinite = 1000000;

/// Formats a tree score: "+0.35", "mate", or "+∞" for the open window edges.
String _fmt(int v) {
  if (v.abs() >= _infinite) return v > 0 ? '+∞' : '−∞';
  if (v.abs() > _mate - 200) return v > 0 ? 'mate' : '−mate';
  return fmtPawns(v);
}

const _cutoffColor = AppColors.neg;
const _skippedColor = AppColors.muted;
const _bestColor = AppColors.pos;

/// The "Search tree" tab: runs a small alpha-beta search (1 to 3 half-moves)
/// that records every move it looks at, and shows it as an expandable tree.
/// It makes pruning visible: once a move causes a cutoff, the moves after it
/// are marked "skipped" because they were never searched.
class TreePanel extends StatefulWidget {
  const TreePanel({super.key, required this.startFen, required this.moves, required this.fen});

  final String startFen;
  final List<String> moves;

  /// FEN of the current position, to notice when the board has changed since the trace.
  final String fen;

  @override
  State<TreePanel> createState() => _TreePanelState();
}

class _TreePanelState extends State<TreePanel> {
  int _depth = 2;
  bool _running = false;
  String? _error;
  String? _tracedFen;
  TraceResult? _result;
  int _cutoffs = 0;
  int _skipped = 0;

  /// Asks the engine for the trace, then counts cutoffs and skipped moves.
  Future<void> _run() async {
    setState(() {
      _running = true;
      _error = null;
    });
    final fen = widget.fen;
    try {
      final r = await EngineChannel.trace(widget.startFen, widget.moves, _depth);
      var cut = 0;
      var skipped = 0;
      void walk(List<TraceNode> ns) {
        for (final n in ns) {
          if (n.outcome == 'cutoff') cut++;
          if (n.outcome == 'unexplored') skipped++;
          walk(n.children);
        }
      }

      walk(r.children);
      if (!mounted) return;
      setState(() {
        _result = r;
        _tracedFen = fen;
        _cutoffs = cut;
        _skipped = skipped;
        _running = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _running = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final stale = result != null && _tracedFen != widget.fen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(style: hintStyle, children: [
            const TextSpan(text: 'A small, fully recorded '),
            const TextSpan(text: 'alpha-beta', style: TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(
                text: ' search of the current position. Each move shows its value for the player who plays it, '
                    'and the window '),
            const TextSpan(text: '[α, β]', style: TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(
                text: ' it had to beat: α is the best score the mover is already guaranteed, β is the most the '
                    'opponent will allow. When a move reaches β it is a '),
            const TextSpan(text: 'cutoff', style: TextStyle(color: _cutoffColor, fontWeight: FontWeight.w700)),
            const TextSpan(text: ': the opponent would avoid this line, so the remaining moves are '),
            const TextSpan(text: 'skipped', style: TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(text: ' without being searched.'),
          ]),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<int>(
              value: _depth,
              items: const [
                DropdownMenuItem(value: 1, child: Text('Depth 1 ply')),
                DropdownMenuItem(value: 2, child: Text('Depth 2 plies')),
                DropdownMenuItem(value: 3, child: Text('Depth 3 plies')),
              ],
              onChanged: (v) => setState(() => _depth = v ?? 2),
            ),
            FilledButton(
              onPressed: _running ? null : _run,
              child: Text(_running ? 'Tracing…' : 'Trace this position'),
            ),
            if (stale) const Text('The board changed. Trace again.', style: mutedStyle),
          ],
        ),
        if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.neg)),
        if (result != null && !stale) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 14, runSpacing: 4, children: [
            KeyValue('Best', '${result.bestSan} (${_fmt(result.score)})'),
            KeyValue('Nodes visited', fmtInt(result.nodes)),
            KeyValue('Cutoffs', '$_cutoffs'),
            KeyValue('Moves skipped', fmtInt(_skipped)),
            if (result.truncated) const Text('(node limit reached)', style: mutedStyle),
          ]),
          const SizedBox(height: 8),
          for (final n in result.children) _TreeRow(key: ValueKey(n.id), node: n, level: 0),
        ],
      ],
    );
  }
}

/// One move in the tree. Tap it to show or hide the replies to it.
class _TreeRow extends StatefulWidget {
  const _TreeRow({super.key, required this.node, required this.level});

  final TraceNode node;
  final int level;

  @override
  State<_TreeRow> createState() => _TreeRowState();
}

class _TreeRowState extends State<_TreeRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final hasKids = node.children.isNotEmpty;
    final unexplored = node.outcome == 'unexplored';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: hasKids ? () => setState(() => _open = !_open) : null,
          child: Container(
            padding: EdgeInsets.only(left: widget.level * 18.0 + 4, top: 4, bottom: 4, right: 4),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  width: 3,
                  color: switch (node.outcome) {
                    'new best' => _bestColor,
                    'cutoff' => _cutoffColor,
                    _ => Colors.transparent,
                  },
                ),
              ),
            ),
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(width: 12, child: Text(hasKids ? (_open ? '▾' : '▸') : '', style: mutedStyle)),
                SizedBox(
                  width: 56,
                  child: Text(
                    node.san,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: unexplored ? AppColors.muted : AppColors.text,
                    ),
                  ),
                ),
                if (unexplored)
                  const Tag('skipped', _skippedColor)
                else ...[
                  Text(_fmt(node.value ?? 0), style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                  Text('[${_fmt(node.alpha)}, ${_fmt(node.beta)}]', style: mutedStyle),
                  if (node.outcome == 'new best') const Tag('new best', _bestColor),
                  if (node.outcome == 'cutoff') Tag('cutoff, ${node.skipped} skipped', _cutoffColor),
                  if (hasKids) Text('${node.children.length} replies', style: const TextStyle(color: AppColors.muted, fontSize: 11.5)),
                ],
              ],
            ),
          ),
        ),
        if (_open)
          for (final c in node.children) _TreeRow(key: ValueKey(c.id), node: c, level: widget.level + 1),
      ],
    );
  }
}
