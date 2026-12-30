import 'package:flutter_test/flutter_test.dart';
import 'package:signal_bot/main.dart';

void main() {
  test('uptrend gives UP signal', () {
    final candles = List.generate(120, (i) {
      final p = 100.0 + i * 0.5;
      return Candle(i, p, p + 1, p - 1, p + 0.4, 10);
    });
    final a = analyze(candles);
    expect(a.score, greaterThan(25));
    expect(a.signal, 'UP / BUY');
  });
  test('downtrend gives DOWN signal', () {
    final candles = List.generate(120, (i) {
      final p = 200.0 - i * 0.5;
      return Candle(i, p, p + 1, p - 1, p - 0.4, 10);
    });
    final a = analyze(candles);
    expect(a.score, lessThan(-25));
    expect(a.signal, 'DOWN / SELL');
  });
  test('rsi bounds', () {
    expect(rsi(List.generate(50, (i) => 100.0 + i)), 100);
  });
}
