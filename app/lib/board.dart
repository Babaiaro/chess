import 'dart:math' as math;

import 'package:flutter/material.dart';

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

/// Draws a chess piece glyph with an outline so both colours read on both square colours.
class PieceGlyph extends StatelessWidget {
  const PieceGlyph({super.key, required this.piece, required this.size});

  final int piece;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isWhite = pieceColor(piece) == white;
    final glyph = _glyphs[pieceType(piece)];
    final base = TextStyle(fontSize: size, height: 1.0);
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
  }
}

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
  final int side;
  final bool flipped;
  final int selected;
  final Set<int> targets;
  final (int, int)? lastMove;
  final int checkSquare;
  final List<BoardArrow> arrows;

  /// Optional heatmap, values in [-1, 1] (positive = good for White).
  final List<double>? heat;
  final List<String?>? heatLabels;
  final bool interactive;
  final ValueChanged<int> onSquare;
  final ValueChanged<int> onDragStart;
  final void Function(int from, int to) onDrop;

  @override
  State<ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<ChessBoard> {
  int _dragFrom = -1;
  Offset _dragPos = Offset.zero;

  int _squareAt(Offset p, double sq) {
    final col = (p.dx / sq).floor();
    final row = (p.dy / sq).floor();
    if (col < 0 || col > 7 || row < 0 || row > 7) return -1;
    final file = widget.flipped ? 7 - col : col;
    final rank = widget.flipped ? row : 7 - row;
    return rank * 8 + file;
  }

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
        final isTarget = widget.targets.contains(i);

        Color? overlay;
        if (i == widget.selected) {
          overlay = const Color(0x8CFFD54F);
        } else if (last != null && (i == last.$1 || i == last.$2)) {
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
              if (widget.flipped ? file == 7 : file == 0)
                Positioned(
                  left: sq * 0.05,
                  top: sq * 0.02,
                  child: Text('${rank + 1}', style: _coordStyle(sq, light)),
                ),
              if (widget.flipped ? rank == 7 : rank == 0)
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

      children.add(Positioned.fill(
        child: IgnorePointer(
          child: CustomPaint(painter: _ArrowPainter(widget.arrows, widget.flipped)),
        ),
      ));

      if (_dragFrom >= 0 && widget.board[_dragFrom] != 0) {
        children.add(Positioned(
          left: _dragPos.dx - sq * 0.6,
          top: _dragPos.dy - sq * 0.6,
          width: sq * 1.2,
          height: sq * 1.2,
          child: IgnorePointer(child: Center(child: PieceGlyph(piece: widget.board[_dragFrom], size: sq * 0.95))),
        ));
      }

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
      final dir = delta / len;
      final normal = Offset(-dir.dy, dir.dx);
      final w = a.width * sq;
      final headLen = w * 3;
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
