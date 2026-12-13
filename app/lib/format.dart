// Small helpers that turn engine numbers into text for the screen.
// Scores come from the engine in centipawns (100 = one pawn).
import 'engine.dart';

/// Format a score (side-to-move view) from White's point of view, e.g. "+0.35" or "M3".
String formatScore(int score, int? mate, int side) {
  final sign = side == white ? 1 : -1;
  if (mate != null) {
    final m = mate * sign;
    return m > 0 ? 'M$m' : '-M${-m}';
  }
  final v = score * sign / 100;
  return (v > 0 ? '+' : '') + v.toStringAsFixed(2);
}

/// White-view score in pawns, clamped for the eval bar. Mates map to ±10.
double whiteScore(int score, int? mate, int side) {
  final sign = side == white ? 1 : -1;
  if (mate != null) return mate * sign > 0 ? 10 : -10;
  return (score * sign / 100).clamp(-10, 10).toDouble();
}

/// "12. Nf3 Nc6 13. Bb5" style numbering for a line starting at (fullmove, side).
String numberLine(List<String> san, int fullmove, int side) {
  final out = StringBuffer();
  var n = fullmove;
  var s = side;
  for (var i = 0; i < san.length; i++) {
    if (s == white) {
      out.write('$n. ');
    } else if (i == 0) {
      out.write('$n… ');
    }
    out.write('${san[i]} ');
    if (s != white) n++;
    s ^= 1;
  }
  return out.toString().trim();
}

/// 1234567 -> "1,234,567".
String fmtInt(int n) {
  final digits = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// a as a percentage of b, e.g. "42%", or "—" when b is 0.
String fmtPct(int a, int b) => b != 0 ? '${(a / b * 100).round()}%' : '—';

/// Signed pawns with two decimals, e.g. "+1.25".
String fmtPawns(int centipawns) => (centipawns > 0 ? '+' : '') + (centipawns / 100).toStringAsFixed(2);
