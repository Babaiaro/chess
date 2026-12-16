import 'package:flutter_test/flutter_test.dart';
import 'package:inside_chess/online.dart';

OnlineClock clock({int running = -1}) => OnlineClock.fromJson({
      'initialMs': 300000,
      'incrementMs': 3000,
      'whiteMs': 120000,
      'blackMs': 90000,
      'running': running,
    });

void main() {
  test('a stopped clock shows the server time', () {
    final c = clock();
    expect(c.msLeft(0), 120000);
    expect(c.msLeft(1), 90000);
    expect(c.label, '5+3');
  });

  test('only the running side counts down', () async {
    final c = clock(running: 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.msLeft(0), 120000);
    expect(c.msLeft(1), lessThanOrEqualTo(89950));
  });

  test('a state without a clock has none', () {
    final s = OnlineState.fromJson({
      'room': 'ABCDE',
      'version': 1,
      'startFen': 'x',
      'moves': <Object?>[],
      'whiteJoined': true,
      'blackJoined': false,
      'result': '',
    });
    expect(s.clock, isNull);
  });
}
