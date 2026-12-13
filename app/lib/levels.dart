// Difficulty levels for "Play vs engine". Weaker levels look less far ahead AND
// sometimes pick a worse move on purpose: with probability [Level.mistakeRate]
// they choose at random among the candidate moves that score within
// [Level.window] centipawns of the best one.
import 'dart:math' as math;

import 'engine.dart';

class Level {
  const Level({
    required this.id,
    required this.name,
    required this.about,
    required this.maxDepth,
    required this.timeMs,
    required this.candidates,
    required this.mistakeRate,
    required this.window,
  });

  final int id;
  final String name;
  final String about;
  final int maxDepth;
  final int timeMs;

  /// How many candidate moves the engine considers (multi-PV), so it has worse ones to choose from.
  final int candidates;
  final double mistakeRate;

  /// Largest loss (centipawns) a deliberate mistake may cost.
  final int window;
}

const levels = [
  Level(id: 1, name: 'Beginner', about: 'Looks one move ahead and often blunders pieces.', maxDepth: 1, timeMs: 300, candidates: 5, mistakeRate: 0.6, window: 400),
  Level(id: 2, name: 'Easy', about: 'Sees simple threats, still makes clear mistakes.', maxDepth: 2, timeMs: 500, candidates: 4, mistakeRate: 0.4, window: 200),
  Level(id: 3, name: 'Medium', about: 'Plays decent chess with the occasional slip.', maxDepth: 3, timeMs: 1000, candidates: 3, mistakeRate: 0.2, window: 100),
  Level(id: 4, name: 'Hard', about: 'Always plays its best move, looking 6 moves deep.', maxDepth: 6, timeMs: 2000, candidates: 1, mistakeRate: 0, window: 0),
  Level(id: 5, name: 'Master', about: 'Full strength: thinks up to 5 seconds a move.', maxDepth: 20, timeMs: 5000, candidates: 1, mistakeRate: 0, window: 0),
];

const defaultLevel = 2;

Level levelById(int id) => levels.firstWhere((l) => l.id == id, orElse: () => levels[defaultLevel - 1]);

final _random = math.Random();

/// Chooses the move to play from the engine's candidate lines (best first, scores
/// from the mover's view). Never picks a move that walks into a forced mate the
/// best move avoids.
String? pickMove(List<SearchLine> lines, Level level, String? best, [double Function()? rand]) {
  final r = rand ?? _random.nextDouble;
  final usable = lines.where((l) => l.pv.isNotEmpty).toList();
  if (usable.isEmpty || level.mistakeRate <= 0 || r() >= level.mistakeRate) return best;
  final top = usable.first;
  final topMated = top.mate != null && top.mate! < 0;
  final ok = usable.skip(1).where((l) {
    if (l.mate != null && l.mate! < 0 && !topMated) return false;
    return top.score - l.score <= level.window;
  }).toList();
  if (ok.isEmpty) return best;
  return ok[(r() * ok.length).floor().clamp(0, ok.length - 1)].pv.first;
}
