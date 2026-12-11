import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inside_chess/learn/lessons.dart';

void main() {
  // flutter test runs from the app folder, so the asset can be read directly.
  final book = LessonBook.parse(File('assets/lessons.json').readAsStringSync());

  test('every lesson belongs to a known type and has steps', () {
    final typeIds = book.types.map((t) => t.id).toSet();
    expect(book.lessons, isNotEmpty);
    for (final l in book.lessons) {
      expect(typeIds, contains(l.type), reason: l.id);
      expect(l.steps, isNotEmpty, reason: l.id);
      expect(l.fen ?? l.steps.first.fen, isNotNull, reason: '${l.id} has no starting position');
    }
  });

  test('every type has at least one lesson', () {
    for (final t in book.types) {
      expect(book.ofType(t.id), isNotEmpty, reason: t.id);
    }
  });

  test('a step accepts its move and its alternatives only', () {
    final rooks = book.lessons.firstWhere((l) => l.id == 'open-file').steps.first;
    expect(rooks.accepts('f1d1'), isTrue);
    expect(rooks.accepts('a1e1'), isTrue);
    expect(rooks.accepts('g1h1'), isFalse);
  });

  test('famous-game lessons name the players and start mid-game', () {
    final famous = book.lessons.where((l) => l.game != null).toList();
    expect(famous, isNotEmpty);
    for (final l in famous) {
      expect(l.setup, isNotEmpty, reason: l.id);
    }
    final tal = book.lessons.firstWhere((l) => l.id == 'tal-larsen-1965');
    expect(tal.game!.short, 'Tal vs Larsen, 1965');
  });
}
