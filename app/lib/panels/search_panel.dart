import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../engine.dart';
import '../format.dart';
import '../theme.dart';
import 'common.dart';

/// The "Search" tab: what the engine is thinking right now.
///
/// Shows the candidate lines, a row per finished search depth (iterative
/// deepening), and counters for each search technique. Everything comes from
/// the engine's progress reports, which arrive several times per second.
class SearchPanel extends StatelessWidget {
  const SearchPanel({
    super.key,
    required this.info,
    required this.depthLog,
    required this.thinking,
    required this.side,
    required this.fullmove,
  });

  /// The latest report, or null before the first one.
  final SearchInfo? info;

  /// One report per completed depth, for the iterative-deepening table.
  final List<SearchInfo> depthLog;
  final bool thinking;

  /// Side to move in the searched position (scores are shown from White's view).
  final int side;

  /// Move number, for numbering the candidate lines ("12. Nf3 Nc6").
  final int fullmove;

  @override
  Widget build(BuildContext context) {
    final info = this.info;
    // Nothing searched yet: explain how the engine works instead.
    if (info == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            thinking
                ? 'Starting search…'
                : 'No search yet. Switch to Analyze mode, or play a move against the engine, to watch it think.',
            style: mutedStyle,
          ),
          const SizedBox(height: 12),
          const _Explainer(),
        ],
      );
    }
    final s = info.stats;
    final maxNodes = depthLog.fold<int>(1, (m, d) => math.max(m, d.stats.nodes));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: thinking ? AppColors.pos : AppColors.muted,
                ),
              ),
              const SizedBox(width: 6),
              Text(thinking ? 'Thinking' : 'Finished'),
            ]),
            KeyValue('Depth', '${info.depth}/${info.seldepth}'),
            KeyValue('Nodes', fmtInt(s.nodes)),
            KeyValue('Speed', '${fmtInt((info.nps / 1000).round())}k/s'),
            KeyValue('Time', '${(info.timeMs / 1000).toStringAsFixed(1)}s'),
          ],
        ),
        const SectionTitle('Candidate lines'),
        const Text('The best sequences found so far, for both sides. Line 1 is what the engine will play.',
            style: hintStyle),
        const SizedBox(height: 6),
        for (var i = 0; i < info.lines.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 20, child: Text('${i + 1}.', style: mutedStyle)),
                SizedBox(
                  width: 62,
                  child: Text(
                    formatScore(info.lines[i].score, info.lines[i].mate, side),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: _scoreColor(info.lines[i], side),
                    ),
                  ),
                ),
                Expanded(child: Text(numberLine(info.lines[i].san, fullmove, side))),
              ],
            ),
          ),
        const SectionTitle('Iterative deepening'),
        const Text(
          'The engine searches 1 move ahead, then 2, then 3… Each depth costs several times more nodes than the '
          'last; that growth rate is the effective branching factor. Good move ordering keeps it small.',
          style: hintStyle,
        ),
        const SizedBox(height: 6),
        Table(
          columnWidths: const {
            0: FixedColumnWidth(44),
            1: FixedColumnWidth(58),
            2: FixedColumnWidth(58),
            3: FixedColumnWidth(84),
            4: FlexColumnWidth(),
            5: FixedColumnWidth(40),
          },
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            const TableRow(children: [
              TableHeader('Depth'),
              TableHeader('Best'),
              TableHeader('Score'),
              TableHeader('Nodes'),
              SizedBox(),
              TableHeader('×'),
            ]),
            for (var i = 0; i < depthLog.length; i++)
              TableRow(children: [
                TableText('${depthLog[i].depth}'),
                TableText(depthLog[i].lines.isNotEmpty && depthLog[i].lines[0].san.isNotEmpty
                    ? depthLog[i].lines[0].san[0]
                    : ''),
                TableText(depthLog[i].lines.isNotEmpty
                    ? formatScore(depthLog[i].lines[0].score, depthLog[i].lines[0].mate, side)
                    : ''),
                TableText(fmtInt(depthLog[i].stats.nodes)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: math.max(
                        0.02, math.log(depthLog[i].stats.nodes + 1) / math.log(maxNodes + 1)).clamp(0.0, 1.0).toDouble(),
                    child: Container(height: 8, color: AppColors.blue),
                  ),
                ),
                TableText(
                  i > 0
                      ? (depthLog[i].stats.nodes / math.max(depthLog[i - 1].stats.nodes, 1)).toStringAsFixed(1)
                      : '',
                  muted: true,
                ),
              ]),
          ],
        ),
        const SectionTitle('What the search did'),
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth > 520 ? 4 : 2;
          final w = (c.maxWidth - (cols - 1) * 8) / cols;
          final stats = [
            _Stat('Quiescence nodes', fmtPct(s.qnodes, s.nodes),
                'Share of nodes spent resolving captures at the horizon, so the engine never stops mid-exchange.'),
            _Stat('Move ordering', fmtPct(s.firstMoveCutoffs, s.betaCutoffs),
                'How often the first move tried was already good enough to cut off the branch. Higher = less wasted work.'),
            _Stat('Beta cutoffs', fmtInt(s.betaCutoffs),
                'Branches abandoned because the opponent would never allow them.'),
            _Stat('Transposition hits', fmtPct(s.ttHits, s.ttProbes),
                'Positions already seen via a different move order, found in memory.'),
            _Stat('Memory cutoffs', fmtInt(s.ttCutoffs),
                'Times a remembered result was good enough to skip searching a position again.'),
            _Stat('Null-move cutoffs', fmtInt(s.nullCutoffs),
                '"Even if I pass, I\'m still winning here", so the branch is pruned.'),
            _Stat('Late move reductions', fmtInt(s.lmrReductions),
                'Quiet moves ordered late searched shallower. ${fmtInt(s.lmrResearches)} had to be re-searched at full depth.'),
            _Stat('PVS re-searches', fmtInt(s.pvsResearches),
                'Moves that beat the cheap null-window test and needed a full search.'),
          ];
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final st in stats) SizedBox(width: w, child: st)],
          );
        }),
      ],
    );
  }

  /// Green if the line is good for White, red if good for Black.
  static Color _scoreColor(SearchLine l, int side) {
    final w = (l.mate != null ? l.mate!.sign * 1000 : l.score) * (side == white ? 1 : -1);
    return scoreColor(w);
  }
}

/// One counter card: a big value, its name, and a sentence explaining it.
class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.note);

  final String label;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.bg,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 4),
          Text(note, style: const TextStyle(color: AppColors.muted, fontSize: 11.5, height: 1.35)),
        ],
      ),
    );
  }
}

/// The five steps of a chess search, shown before the first search.
class _Explainer extends StatelessWidget {
  const _Explainer();

  @override
  Widget build(BuildContext context) {
    const steps = [
      ('Generate moves', 'every legal move in the position.'),
      ('Look ahead', 'for each move, consider every reply, then every reply to that… (a tree).'),
      ('Evaluate', 'at the end of each branch, score the position (see the Evaluation tab).'),
      ('Minimax', 'assume both sides pick their best move; back the scores up the tree.'),
      ('Prune', 'alpha-beta skips branches that cannot change the decision (see the Search tree tab).'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('How this engine thinks', style: headingStyle),
        const SizedBox(height: 6),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${i + 1}. '),
              TextSpan(text: steps[i].$1, style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: ': ${steps[i].$2}'),
            ])),
          ),
      ],
    );
  }
}
