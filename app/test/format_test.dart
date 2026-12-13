import 'package:flutter_test/flutter_test.dart';
import 'package:inside_chess/engine.dart';
import 'package:inside_chess/format.dart';

void main() {
  test('formatScore shows White\'s view', () {
    expect(formatScore(35, null, white), '+0.35');
    expect(formatScore(35, null, black), '-0.35');
    expect(formatScore(0, 3, white), 'M3');
    expect(formatScore(0, 3, black), '-M3');
  });

  test('numberLine numbers moves from either side', () {
    expect(numberLine(['e4', 'e5', 'Nf3'], 1, white), '1. e4 e5 2. Nf3');
    expect(numberLine(['Nc6', 'Bb5'], 12, black), '12… Nc6 13. Bb5');
  });

  test('fmtInt adds thousands separators', () {
    expect(fmtInt(0), '0');
    expect(fmtInt(1234567), '1,234,567');
    expect(fmtInt(-1000), '-1,000');
  });

  test('square helpers match the engine\'s indexing', () {
    expect(squareIndex('a1'), 0);
    expect(squareIndex('h8'), 63);
    expect(uciFrom('e2e4'), 12);
    expect(uciTo('e2e4'), 28);
    expect(uciPromo('e7e8q'), 5);
    expect(uciPromo('e2e4'), 0);
  });
}
