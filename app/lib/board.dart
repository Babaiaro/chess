// The chess board widget: squares, pieces, highlights, heatmap and arrows.
//
// It only draws what it is given and reports taps and drags back to the
// screen (home.dart); it doesn't know the rules. Squares are numbered
// rank * 8 + file, so a1 = 0, h1 = 7, a8 = 56 and h8 = 63, the same as the
// engine sends them.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'appearance.dart';
import 'engine.dart';
import 'theme.dart';

/// One of the engine's candidate moves, drawn as an arrow on the board.
class BoardArrow {
  const BoardArrow({required this.from, required this.to, required this.color, required this.width, this.label});

  /// Board indices (rank * 8 + file).
  final int from;
  final int to;
  final Color color;

  /// Line width as a fraction of a square.
  final double width;
  final String? label;
}

// Filled glyphs for both colours (we colour them ourselves). U+FE0E asks for
// the text form, so platforms don't swap in a coloured emoji pawn.
const _glyphs = ['', '♟︎', '♞︎', '♝︎', '♜︎', '♛︎', '♚︎'];

// Outline glyphs, drawn on top of a white filled glyph for the Diagram style.
const _hollowGlyphs = ['', '♙︎', '♘︎', '♗︎', '♖︎', '♕︎', '♔︎'];
const _letters = ['', 'P', 'N', 'B', 'R', 'Q', 'K'];

/// Draws a chess piece in the style picked under Appearance (see [PieceStyle]).
class PieceGlyph extends StatelessWidget {
  const PieceGlyph({super.key, required this.piece, required this.size, this.style});

  final int piece;
  final double size;

  /// Overrides the chosen style, for the previews in the Appearance dialog.
  final PieceStyle? style;

  @override
  Widget build(BuildContext context) {
    final isWhite = pieceColor(piece) == white;
    final type = pieceType(piece);
    final base = TextStyle(fontSize: size, height: 1.0);
    switch (style ?? appearance.pieces) {
      case PieceStyle.classic:
        // Solid shapes with an outline so both colours read on both square colours.
        final glyph = _glyphs[type];
        return Stack(
          alignment: Alignment.center,
          children: [
            Text(
              glyph,
              style: base.copyWith(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = size * 0.07
                  ..strokeJoin = StrokeJoin.round
                  ..color = isWhite ? const Color(0xFF2A2A2A) : const Color(0xCCF0F0F0),
              ),
            ),
            Text(glyph, style: base.copyWith(color: isWhite ? Colors.white : const Color(0xFF1C1C1C))),
          ],
        );
      case PieceStyle.diagram:
        // White: a white silhouette under the black outline glyph. Black: solid black.
        if (!isWhite) return Text(_glyphs[type], style: base.copyWith(color: const Color(0xFF111111)));
        return Stack(
          alignment: Alignment.center,
          children: [
            Text(_glyphs[type], style: base.copyWith(color: Colors.white)),
            Text(_hollowGlyphs[type], style: base.copyWith(color: const Color(0xFF111111))),
          ],
        );
      case PieceStyle.letters:
        final d = size * 0.86;
        return Container(
          width: d,
          height: d,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isWhite ? const Color(0xFFF7F7F7) : const Color(0xFF222222),
            border: Border.all(
              color: isWhite ? const Color(0xFF2A2A2A) : const Color(0xFFBBBBBB),
              width: size * 0.04,
            ),
            boxShadow: [BoxShadow(color: const Color(0x55000000), blurRadius: size * 0.06, offset: Offset(0, size * 0.03))],
          ),
          child: Text(
            _letters[type],
            style: TextStyle(
              fontSize: size * 0.5,
              height: 1.0,
              fontWeight: FontWeight.w800,
              color: isWhite ? const Color(0xFF1C1C1C) : const Color(0xFFF2F2F2),
            ),
          ),
        );
    }
  }
}

/// An 8x8 chess board. Taps call [onSquare]; dragging one of the side to
/// move's pieces calls [onDragStart] and then [onDrop].
class ChessBoard extends StatefulWidget {
  const ChessBoard({
    super.key,
    required this.board,
    required this.side,
    required this.flipped,
    required this.selected,
    required this.targets,
    required this.lastMove,
    required this.checkSquare,
    required this.arrows,
    required this.interactive,
    required this.onSquare,
    required this.onDragStart,
    required this.onDrop,
    this.heat,
    this.heatLabels,
  });

  /// 64 piece codes, indexed rank*8+file.
  final List<int> board;
  /// Side to move; only its pieces can be dragged.
  final int side;

  /// True to show the board from Black's side.
  final bool flipped;

  /// Highlighted square of the picked-up piece, or -1.
  final int selected;

  /// Squares the selected piece can move to.
  final Set<int> targets;

  /// From and to squares of the last move, highlighted in yellow.
  final (int, int)? lastMove;

  /// The king in check (glows red), or -1.
  final int checkSquare;

  /// The engine's candidate moves.
  final List<BoardArrow> arrows;

  /// Optional heatmap, values in [-1, 1] (positive = good for White).
  final List<double>? heat;
  /// Small numbers drawn in the corner of heatmap squares.
  final List<String?>? heatLabels;

  /// False while you may not move (engine's turn, game over): dragging is ignored.
  final bool interactive;
  final ValueChanged<int> onSquare;
  final ValueChanged<int> onDragStart;
  final void Function(int from, int to) onDrop;

  @override
  State<ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<ChessBoard> {
  /// The square a piece is being dragged from, or -1 when not dragging.
  int _dragFrom = -1;

  /// Where the finger is, so the dragged piece can follow it.
  Offset _dragPos = Offset.zero;

  /// Which square is under a point on the board (taking flipping into account).
  int _squareAt(Offset p, double sq) {
    final col = (p.dx / sq).floor();
    final row = (p.dy / sq).floor();
    if (col < 0 || col > 7 || row < 0 || row > 7) return -1;
    final file = widget.flipped ? 7 - col : col;
    final rank = widget.flipped ? row : 7 - row;
    return rank * 8 + file;
  }

  /// Where a square is drawn on screen.
  Offset _topLeft(int index, double sq) {
    final file = index % 8;
    final rank = index ~/ 8;
    final col = widget.flipped ? 7 - file : file;
    final row = widget.flipped ? rank : 7 - rank;
    return Offset(col * sq, row * sq);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.maxWidth;
      final sq = size / 8;
      final children = <Widget>[];

      for (var i = 0; i < 64; i++) {
        final file = i % 8;
        final rank = i ~/ 8;
        final light = (rank + file) % 2 == 1;
        final tl = _topLeft(i, sq);
        final piece = widget.board[i];
        final last = widget.lastMove;
        final h = widget.heat?[i] ?? 0;
        final label = widget.heatLabels?[i];
        final isTarget = appearance.legalMoves && widget.targets.contains(i);

        // Each square is a stack of layers, bottom to top: square colour,
        // selection/last-move highlight, check glow, heatmap, labels,
        // piece, and the move-target marker.
        Color? overlay;
        if (i == widget.selected) {
          overlay = const Color(0x8CFFD54F);
        } else if (appearance.lastMove && last != null && (i == last.$1 || i == last.$2)) {
          overlay = const Color(0x59FFD54F);
        }

        children.add(Positioned(
          left: tl.dx,
          top: tl.dy,
          width: sq,
          height: sq,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: light ? AppColors.lightSquare : AppColors.darkSquare),
              if (overlay != null) ColoredBox(color: overlay),
              if (i == widget.checkSquare)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(colors: [Color(0xE6FF3030), Color(0x00FF3030)]),
                  ),
                ),
              if (widget.heat != null && h != 0)
                ColoredBox(
                  color: (h > 0 ? const Color(0xFF2ECC71) : const Color(0xFFE74C3C))
                      .withAlpha((math.min(h.abs(), 1.0) * 0.65 * 255).round()),
                ),
              if (label != null)
                Positioned(
                  right: sq * 0.05,
                  top: sq * 0.03,
                  child: Text(label,
                      style: TextStyle(
                          fontSize: sq * 0.2, fontWeight: FontWeight.w700, color: const Color(0xFF111111))),
                ),
              if (appearance.coordinates && (widget.flipped ? file == 7 : file == 0))
                Positioned(
                  left: sq * 0.05,
                  top: sq * 0.02,
                  child: Text('${rank + 1}', style: _coordStyle(sq, light)),
                ),
              if (appearance.coordinates && (widget.flipped ? rank == 7 : rank == 0))
                Positioned(
                  right: sq * 0.06,
                  bottom: sq * 0.01,
                  child: Text('abcdefgh'[file], style: _coordStyle(sq, light)),
                ),
              if (piece != 0)
                Opacity(
                  opacity: _dragFrom == i ? 0.3 : 1,
                  child: Center(child: PieceGlyph(piece: piece, size: sq * 0.78)),
                ),
              if (isTarget)
                // An empty target square gets a dot; a capture gets a ring around the piece.
                Center(
                  child: piece != 0
                      ? Container(
                          width: sq * 0.92,
                          height: sq * 0.92,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0x55000000), width: sq * 0.07),
                          ),
                        )
                      : Container(
                          width: sq * 0.3,
                          height: sq * 0.3,
                          decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x40000000)),
                        ),
                ),
            ],
          ),
        ));
      }

      // Arrows go over all the squares. IgnorePointer lets taps pass through them.
      children.add(Positioned.fill(
        child: IgnorePointer(
          child: CustomPaint(painter: _ArrowPainter(widget.arrows, widget.flipped)),
        ),
      ));

      // The piece being dragged, drawn a little larger under the finger.
      if (_dragFrom >= 0 && widget.board[_dragFrom] != 0) {
        children.add(Positioned(
          left: _dragPos.dx - sq * 0.6,
          top: _dragPos.dy - sq * 0.6,
          width: sq * 1.2,
          height: sq * 1.2,
          child: IgnorePointer(child: Center(child: PieceGlyph(piece: widget.board[_dragFrom], size: sq * 0.95))),
        ));
      }

      // One gesture detector for the whole board: a tap selects or moves; a drag
      // (pan) picks a piece up, follows the finger and drops it on release.
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final s = _squareAt(d.localPosition, sq);
          if (s >= 0) widget.onSquare(s);
        },
        onPanStart: (d) {
          if (!widget.interactive) return;
          final s = _squareAt(d.localPosition, sq);
          if (s < 0) return;
          final p = widget.board[s];
          if (p == 0 || pieceColor(p) != widget.side) return;
          setState(() {
            _dragFrom = s;
            _dragPos = d.localPosition;
          });
          widget.onDragStart(s);
        },
        onPanUpdate: (d) {
          if (_dragFrom < 0) return;
          setState(() => _dragPos = d.localPosition);
        },
        onPanEnd: (_) {
          if (_dragFrom < 0) return;
          final from = _dragFrom;
          final to = _squareAt(_dragPos, sq);
          setState(() => _dragFrom = -1);
          if (to >= 0 && to != from) widget.onDrop(from, to);
        },
        onPanCancel: () => setState(() => _dragFrom = -1),
        child: SizedBox(width: size, height: size, child: Stack(clipBehavior: Clip.none, children: children)),
      );
    });
  }

  TextStyle _coordStyle(double sq, bool light) => TextStyle(
        fontSize: sq * 0.17,
        fontWeight: FontWeight.w600,
        color: light ? AppColors.darkSquare : AppColors.lightSquare,
      );
}

/// Draws the engine's candidate moves as arrows, with an optional score label.
class _ArrowPainter extends CustomPainter {
  _ArrowPainter(this.arrows, this.flipped);

  final List<BoardArrow> arrows;
  final bool flipped;

  Offset _center(int index, double sq) {
    final file = index % 8;
    final rank = index ~/ 8;
    final col = flipped ? 7 - file : file;
    final row = flipped ? rank : 7 - rank;
    return Offset((col + 0.5) * sq, (row + 0.5) * sq);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final sq = size.width / 8;
    for (final a in arrows) {
      final start = _center(a.from, sq);
      final target = _center(a.to, sq);
      final delta = target - start;
      final len = delta.distance;
      if (len == 0) continue;
      // dir points along the arrow; normal points sideways (for the head's width).
      final dir = delta / len;
      final normal = Offset(-dir.dy, dir.dx);
      final w = a.width * sq;
      final headLen = w * 3;
      // The tip stops just short of the target square's centre, and the shaft
      // stops where the triangular head begins.
      final tip = target - dir * (sq * 0.15);
      final neck = tip - dir * headLen;

      canvas.drawLine(
        start,
        neck,
        Paint()
          ..color = a.color
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round,
      );
      final head = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(neck.dx + normal.dx * headLen / 2, neck.dy + normal.dy * headLen / 2)
        ..lineTo(neck.dx - normal.dx * headLen / 2, neck.dy - normal.dy * headLen / 2)
        ..close();
      canvas.drawPath(head, Paint()..color = a.color);

      // Score label (e.g. "+0.35") in a dark box just above the target square
      final label = a.label;
      if (label != null) {
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(fontSize: sq * 0.2, fontWeight: FontWeight.w700, color: Colors.white),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final c = target - Offset(0, sq * 0.32);
        final box = Rect.fromCenter(center: c, width: tp.width + sq * 0.12, height: tp.height + sq * 0.04);
        canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(sq * 0.06)), Paint()..color = const Color(0xCC000000));
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
      }
    }
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.arrows != arrows || old.flipped != flipped;
}
