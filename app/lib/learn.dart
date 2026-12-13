// Content for the Learn tabs, read from assets/learn.json. Each item can be shown on the board:
//  - `moves` (UCI, from the start position) for openings and defenses
//  - `fen` for a position that shows a tactic or a concept
// `key` is the winning first move (UCI). The engine tests (engine/test.sh) check that every
// move is legal and that the engine agrees with every `key`.
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

class LearnItem {
  LearnItem.fromJson(Map<String, dynamic> m)
      : name = m['name'] as String,
        line = m['line'] as String?,
        about = m['about'] as String,
        moves = (m['moves'] as List<dynamic>? ?? const []).cast<String>(),
        fen = m['fen'] as String?,
        key = m['key'] as String?,
        answer = m['answer'] as String?,
        play = m['how'] == 'play';

  final String name;

  /// The moves as people write them, shown next to the name.
  final String? line;
  final String about;
  final List<String> moves;
  final String? fen;

  /// For puzzles: the first move of the solution, in UCI.
  final String? key;

  /// For puzzles: the solution in words, hidden until asked for.
  final String? answer;

  /// True: you play the side to move against the engine. False: you move both sides (Analyze).
  final bool play;
}

class LearnGroup {
  LearnGroup.fromJson(Map<String, dynamic> m)
      : id = m['id'] as String,
        tab = m['tab'] as String,
        title = m['title'] as String,
        intro = m['intro'] as String,
        items = (m['items'] as List<dynamic>).map((i) => LearnItem.fromJson(i as Map<String, dynamic>)).toList();

  final String id;
  final String tab;
  final String title;
  final String intro;
  final List<LearnItem> items;
}

List<LearnGroup> parseLearn(String json) =>
    (jsonDecode(json) as List<dynamic>).map((g) => LearnGroup.fromJson(g as Map<String, dynamic>)).toList();

Future<List<LearnGroup>> loadLearn() async => parseLearn(await rootBundle.loadString('assets/learn.json'));
