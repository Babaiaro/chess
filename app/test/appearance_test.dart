import 'package:flutter_test/flutter_test.dart';
import 'package:inside_chess/appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('choices are saved and restored', () async {
    SharedPreferences.setMockInitialValues({});
    final a = Appearance();
    await a.load();
    a.dark = false;
    a.board = boardThemeById('blue');
    a.pieces = PieceStyle.letters;
    a.coordinates = false;
    await Future<void>.delayed(Duration.zero); // let the save finish

    final b = Appearance();
    await b.load();
    expect(b.dark, isFalse);
    expect(b.board.id, 'blue');
    expect(b.pieces, PieceStyle.letters);
    expect(b.coordinates, isFalse);
    expect(b.legalMoves, isTrue);
  });

  test('unknown saved values fall back to the defaults', () async {
    SharedPreferences.setMockInitialValues({'appearance.board': 'gone', 'appearance.pieces': 'gone'});
    final a = Appearance();
    await a.load();
    expect(a.board.id, boardThemes.first.id);
    expect(a.pieces, PieceStyle.classic);
  });

  test('reset goes back to the defaults', () async {
    SharedPreferences.setMockInitialValues({});
    final a = Appearance();
    a.dark = false;
    a.lastMove = false;
    a.reset();
    expect(a.dark, isTrue);
    expect(a.lastMove, isTrue);
  });
}
