// The Learn section's content: lesson types (Openings, Tactics, ...) and the
// lessons themselves, loaded from assets/lessons.json.
//
// A lesson is a list of steps. Each step asks you to find one move; if you
// find it, the opponent's scripted reply (if any) is played and the next step
// continues from there. A step can also start a fresh position with its own FEN.
//
// The engine tests (engine/test.sh) replay every lesson in that file, so a
// broken move or a "mate" that isn't checkmate fails the build.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// One kind of lesson, such as "Tactics".
class LessonType {
  LessonType.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        name = j['name'] as String,
        blurb = j['blurb'] as String;

  final String id;
  final String name;

  /// One sentence on what this kind of lesson teaches.
  final String blurb;
}

/// One move to find.
class LessonStep {
  LessonStep.fromJson(Map<String, dynamic> j)
      : fen = j['fen'] as String?,
        prompt = j['prompt'] as String,
        move = j['move'] as String,
        also = (j['also'] as List<dynamic>? ?? const []).cast<String>(),
        reply = j['reply'] as String?,
        mate = j['mate'] as bool? ?? false,
        explain = j['explain'] as String;

  /// Starts a new position here, or null to carry on from the previous step.
  final String? fen;

  /// What to look for.
  final String prompt;

  /// The move to find, in UCI notation ("e2e4", "a7a8q").
  final String move;

  /// Other moves that are just as good.
  final List<String> also;

  /// The opponent's answer, played after you find the move.
  final String? reply;

  /// True if any checkmating move counts, not only [move].
  final bool mate;

  /// Shown once the move is found.
  final String explain;

  /// Whether [uci] is one of the moves this step is looking for.
  bool accepts(String uci) => uci == move || also.contains(uci);
}

/// The real game a lesson comes from.
class FamousGame {
  FamousGame.fromJson(Map<String, dynamic> j)
      : white = j['white'] as String,
        black = j['black'] as String,
        event = j['event'] as String,
        year = (j['year'] as num).toInt();

  final String white;
  final String black;
  final String event;
  final int year;

  /// "Tal vs Larsen, 1965": surnames only, for small labels.
  String get short => '${_surname(white)} vs ${_surname(black)}, $year';

  static String _surname(String name) => name.contains('/') ? name : name.split(' ').last;
}

class Lesson {
  Lesson.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        type = j['type'] as String,
        title = j['title'] as String,
        summary = j['summary'] as String,
        fen = j['fen'] as String?,
        setup = (j['setup'] as List<dynamic>? ?? const []).cast<String>(),
        game = j['game'] == null ? null : FamousGame.fromJson(j['game'] as Map<String, dynamic>),
        steps = (j['steps'] as List<dynamic>)
            .map((s) => LessonStep.fromJson(s as Map<String, dynamic>))
            .toList();

  final String id;

  /// The [LessonType.id] this lesson belongs to.
  final String type;
  final String title;
  final String summary;

  /// The starting position (steps may replace it with their own).
  final String? fen;

  /// Moves already played from [fen] before the first step, in UCI notation.
  final List<String> setup;

  /// The real game this lesson is taken from, if any.
  final FamousGame? game;
  final List<LessonStep> steps;
}

/// Everything in lessons.json.
class LessonBook {
  LessonBook.fromJson(Map<String, dynamic> j)
      : types = (j['types'] as List<dynamic>)
            .map((t) => LessonType.fromJson(t as Map<String, dynamic>))
            .toList(),
        lessons = (j['lessons'] as List<dynamic>)
            .map((l) => Lesson.fromJson(l as Map<String, dynamic>))
            .toList();

  factory LessonBook.parse(String json) => LessonBook.fromJson(jsonDecode(json) as Map<String, dynamic>);

  static Future<LessonBook>? _loading;

  /// Loads assets/lessons.json once and keeps it.
  static Future<LessonBook> load() =>
      _loading ??= rootBundle.loadString('assets/lessons.json').then(LessonBook.parse);

  /// In the order they appear in the file.
  final List<LessonType> types;
  final List<Lesson> lessons;

  /// The lessons of one type, in file order.
  List<Lesson> ofType(String typeId) => lessons.where((l) => l.type == typeId).toList();
}

/// Which lessons you have finished. Kept while the app is open.
class LessonProgress extends ChangeNotifier {
  LessonProgress._();
  static final instance = LessonProgress._();

  final Set<String> _done = {};

  bool isDone(String lessonId) => _done.contains(lessonId);

  int doneIn(Iterable<Lesson> lessons) => lessons.where((l) => _done.contains(l.id)).length;

  void markDone(String lessonId) {
    if (_done.add(lessonId)) notifyListeners();
  }
}
