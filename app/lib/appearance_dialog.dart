// The Appearance dialog: light or dark colours, board colours, piece style and
// board display options, with a small board that previews the choices.
// Every change applies (and is saved) immediately.
import 'package:flutter/material.dart';

import 'appearance.dart';
import 'board.dart';
import 'engine.dart';
import 'panels/common.dart';
import 'theme.dart';

/// Opens the Appearance dialog.
Future<void> showAppearanceDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _AppearanceDialog());

// The preview position: after 1.e4 e5 2.Nf3 Nc6, with White's bishop picked up.
// One string per rank, from rank 8 down to rank 1, as in a FEN.
const _previewRanks = ['r.bqkbnr', 'pppp.ppp', '..n.....', '....p...', '....P...', '.....N..', 'PPPP.PPP', 'RNBQKB.R'];
const _previewLastMove = (57, 42); // b8-c6
const _previewSelected = 5; // f1
const _previewTargets = {12, 19, 26, 33, 40}; // e2, d3, c4, b5, a6

List<int> _previewBoard() {
  const types = {'p': 1, 'n': 2, 'b': 3, 'r': 4, 'q': 5, 'k': 6};
  final board = List.filled(64, 0);
  for (var r = 0; r < 8; r++) {
    for (var f = 0; f < 8; f++) {
      final c = _previewRanks[r][f];
      if (c == '.') continue;
      final color = c == c.toUpperCase() ? white : black;
      board[(7 - r) * 8 + f] = (color << 3) | types[c.toLowerCase()]!;
    }
  }
  return board;
}

class _AppearanceDialog extends StatelessWidget {
  const _AppearanceDialog();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appearance,
      builder: (context, _) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Expanded(
                    child: Text('Appearance', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ]),
                const SizedBox(height: 8),
                Center(
                  child: SizedBox(
                    width: 240,
                    height: 240,
                    child: ChessBoard(
                      board: _previewBoard(),
                      side: white,
                      flipped: false,
                      selected: _previewSelected,
                      targets: _previewTargets,
                      lastMove: _previewLastMove,
                      checkSquare: -1,
                      arrows: const [],
                      interactive: false,
                      onSquare: (_) {},
                      onDragStart: (_) {},
                      onDrop: (from, to) {},
                    ),
                  ),
                ),
                const SectionTitle('Colours'),
                Segmented<bool>(
                  options: const [(true, 'Dark'), (false, 'Light')],
                  value: appearance.dark,
                  onChanged: (v) => appearance.dark = v,
                ),
                const SectionTitle('Board'),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final t in boardThemes)
                      _Choice(
                        label: t.name,
                        selected: appearance.board.id == t.id,
                        onTap: () => appearance.board = t,
                        child: _BoardSwatch(t),
                      ),
                  ],
                ),
                const SectionTitle('Pieces'),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final s in PieceStyle.values)
                      _Choice(
                        label: s.label,
                        selected: appearance.pieces == s,
                        onTap: () => appearance.pieces = s,
                        child: _PieceSample(s),
                      ),
                  ],
                ),
                const SectionTitle('On the board'),
                _Toggle(
                  title: 'Coordinates',
                  subtitle: 'Files a–h and ranks 1–8 along the edges',
                  value: appearance.coordinates,
                  onChanged: (v) => appearance.coordinates = v,
                ),
                _Toggle(
                  title: 'Legal move hints',
                  subtitle: 'Dots and rings where the picked-up piece can go',
                  value: appearance.legalMoves,
                  onChanged: (v) => appearance.legalMoves = v,
                ),
                _Toggle(
                  title: 'Highlight the last move',
                  subtitle: 'Tint the squares it went from and to',
                  value: appearance.lastMove,
                  onChanged: (v) => appearance.lastMove = v,
                ),
                const SizedBox(height: 8),
                Row(children: [
                  TextButton(onPressed: appearance.reset, child: const Text('Reset to defaults')),
                  const Spacer(),
                  FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A tappable tile with a picture and a label, outlined in the accent colour when selected.
class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.selected, required this.onTap, required this.child});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: 92,
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          decoration: BoxDecoration(
            color: AppColors.bg,
            border: Border.all(color: selected ? AppColors.accent : AppColors.line, width: selected ? 2 : 1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(children: [
            SizedBox(height: 52, child: Center(child: child)),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? AppColors.text : AppColors.muted,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A 3x3 patch of a board theme's squares.
class _BoardSwatch extends StatelessWidget {
  const _BoardSwatch(this.theme);

  final BoardTheme theme;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: 51,
        height: 51,
        child: GridView.count(
          crossAxisCount: 3,
          physics: const NeverScrollableScrollPhysics(),
          children: [for (var i = 0; i < 9; i++) ColoredBox(color: i.isEven ? theme.light : theme.dark)],
        ),
      ),
    );
  }
}

/// A white and a black knight drawn in one piece style, on the current board colours.
class _PieceSample extends StatelessWidget {
  const _PieceSample(this.style);

  final PieceStyle style;

  @override
  Widget build(BuildContext context) {
    Widget square(int piece, Color color) => Container(
          width: 34,
          height: 34,
          color: color,
          alignment: Alignment.center,
          child: PieceGlyph(piece: piece, size: 28, style: style),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        square((white << 3) | 2, AppColors.darkSquare),
        square((black << 3) | 2, AppColors.lightSquare),
      ]),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.title, required this.subtitle, required this.value, required this.onChanged});

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      value: value,
      onChanged: onChanged,
      title: Text(title, style: const TextStyle(fontSize: 14)),
      subtitle: Text(subtitle, style: mutedStyle),
      contentPadding: EdgeInsets.zero,
      dense: true,
    );
  }
}
