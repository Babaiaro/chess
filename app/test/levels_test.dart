import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inside_chess/engine.dart';
import 'package:inside_chess/learn.dart';
import 'package:inside_chess/levels.dart';

SearchLine line(String mv, int score, [int? mate]) => SearchLine(score: score, mate: mate, pv: [mv]);

void main() {
  test('top levels always play the best move', () {
    final lines = [line('e2e4', 50), line('d2d4', 40)];
    for (final l in levels.where((l) => l.mistakeRate == 0)) {
      expect(pickMove(lines, l, 'e2e4', () => 0), 'e2e4');
    }
  });

  test('weak levels sometimes pick a worse move within the window', () {
    final lines = [line('e2e4', 50), line('d2d4', 0), line('g1f3', -1000)];
    expect(pickMove(lines, levelById(1), 'e2e4', () => 0), 'd2d4'); // g1f3 is outside the window
  });

  test('never walks into a forced mate the best move avoids', () {
    final lines = [line('e2e4', 0), line('f2f3', -99999, -1)];
    expect(pickMove(lines, levelById(1), 'e2e4', () => 0), 'e2e4');
  });

  test('levels get stronger and unknown ids fall back to the default', () {
    for (var i = 1; i < levels.length; i++) {
      expect(levels[i].maxDepth, greaterThan(levels[i - 1].maxDepth));
      expect(levels[i].mistakeRate, lessThanOrEqualTo(levels[i - 1].mistakeRate));
    }
    expect(levelById(99).id, defaultLevel);
  });

  test('learn.json parses into the four tabs', () {
    final groups = parseLearn(File('assets/learn.json').readAsStringSync());
    expect(groups.map((g) => g.tab), ['Openings', 'Defenses', 'Tactics', 'Strategy & Endgame']);
    for (final it in groups.expand((g) => g.items)) {
      expect(it.moves.isNotEmpty || it.fen != null, isTrue, reason: it.name);
      if (it.key != null) expect(it.play, isTrue, reason: '${it.name} puzzles are played');
    }
  });
}
