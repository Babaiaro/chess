import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine.dart';
import '../format.dart';
import '../theme.dart';
import 'common.dart';

/// What to paint on the board: nothing, how much the engine likes each
/// piece's square (piece-square tables), or who controls each square.
enum HeatMode { none, pst, control }

/// One-sentence explanation of each evaluation term, shown under its name.

const _notes = {
  'Material': 'Pawn 100, knight 320, bishop 330, rook 500, queen 900.',
  'Piece-square tables':
      'A bonus or penalty for each piece on each square (knights like the centre, kings like safety early and activity late).',
  'Pawn structure':
      'Penalties for doubled and isolated pawns, bonuses for passed pawns (bigger the further they are advanced).',
  'Mobility': 'How many squares the knights, bishops, rooks and queens can move to.',
  'King safety': 'Pawns sheltering the king, penalties for open files next to it. Fades out in the endgame.',
  'Bishop pair': 'Two bishops together cover both colours of squares.',
  'Rooks on open files': 'Rooks are strongest on files with no pawns.',
};

/// The "Evaluation" tab: how the engine scores the current position without
/// looking ahead, split into its parts (material, pawn structure, ...).
class EvalPanel extends StatelessWidget {
  const EvalPanel({super.key, required this.ev, required this.heatMode, required this.onHeatMode});

  final EvalBreakdown ev;
  final HeatMode heatMode;
  final ValueChanged<HeatMode> onHeatMode;

  @override
  Widget build(BuildContext context) {
    // Bars are scaled to the biggest non-material term (material is scaled to a
    // queen) so small terms stay visible next to large ones.
    final maxAbs = ev.terms
        .where((t) => t.name != 'Material')
        .fold<int>(30, (m, t) => math.max(m, (t.white - t.black).abs()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 24,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                fmtPawns(ev.total),
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: scoreColor(ev.total)),
              ),
              const Text("static evaluation (White's view, in pawns)", style: mutedStyle),
            ]),
            SizedBox(
              width: 200,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Game phase', style: mutedStyle),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ev.phase / 24,
                    minHeight: 8,
                    backgroundColor: AppColors.line,
                    color: AppColors.blue,
                  ),
                ),
                const SizedBox(height: 2),
                const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text('endgame', style: TextStyle(color: AppColors.muted, fontSize: 11)),
                  Text('middlegame', style: TextStyle(color: AppColors.muted, fontSize: 11)),
                ]),
              ]),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          'This is the score without looking ahead, the number the search uses at the end of every branch. '
          'Each term is blended between middlegame and endgame values by the game phase.',
          style: hintStyle,
        ),
        const SizedBox(height: 8),
        Table(
          columnWidths: const {
            0: FlexColumnWidth(2.2),
            1: FixedColumnWidth(48),
            2: FixedColumnWidth(48),
            3: FixedColumnWidth(48),
            4: FlexColumnWidth(1.3),
          },
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            const TableRow(children: [
              TableHeader('Term'),
              TableHeader('White'),
              TableHeader('Black'),
              TableHeader('Diff'),
              TableHeader('Who it favours'),
            ]),
            for (final t in ev.terms) _row(t, maxAbs),
          ],
        ),
        const SectionTitle('Show on board'),
        Segmented<HeatMode>(
          options: const [
            (HeatMode.none, 'Nothing'),
            (HeatMode.pst, 'Piece placement'),
            (HeatMode.control, 'Square control'),
          ],
          value: heatMode,
          onChanged: onHeatMode,
        ),
        const SizedBox(height: 8),
        Text(
          switch (heatMode) {
            HeatMode.pst =>
              "Green: this piece stands on a square the engine likes (for its owner). Red: a poor square. Numbers are the centipawn bonus or penalty for that piece's owner.",
            HeatMode.control =>
              'Each square shows how many White pieces attack it minus how many Black pieces do. Green = White controls it.',
            HeatMode.none => 'Pick a view to paint the evaluation onto the board.',
          },
          style: hintStyle,
        ),
      ],
    );
  }

  /// One table row: term name and note, White and Black scores, difference, bar.
  TableRow _row(EvalTerm t, int maxAbs) {
    final d = t.white - t.black;
    final w = t.name == 'Material' ? math.min(1.0, d.abs() / 900) : d.abs() / maxAbs;
    final color = d > 0 ? AppColors.pos : (d < 0 ? AppColors.neg : AppColors.text);
    return TableRow(children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.name, style: const TextStyle(fontSize: 13)),
          Text(_notes[t.name] ?? '', style: const TextStyle(color: AppColors.muted, fontSize: 11, height: 1.3)),
        ]),
      ),
      TableText('${t.white}'),
      TableText('${t.black}'),
      TableText('${d > 0 ? '+' : ''}$d', color: color),
      // Diverging bar: left half for Black, right half for White
      SizedBox(
        height: 10,
        child: Row(children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: d < 0 ? FractionallySizedBox(widthFactor: w, child: Container(color: AppColors.neg)) : null,
            ),
          ),
          Container(width: 1, color: AppColors.muted),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: d > 0 ? FractionallySizedBox(widthFactor: w, child: Container(color: AppColors.pos)) : null,
            ),
          ),
        ]),
      ),
    ]);
  }
}
