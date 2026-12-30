import 'package:flutter_test/flutter_test.dart';
import 'package:signal_bot/voice.dart';

void main() {
  test('bangla speech contains BUY and levels', () {
    final t = buildSpeech(pair: 'XAU/USD GOLD', timeframe: '1h', signal: 'UP / BUY',
        confidence: 86, price: 2650.5, stopLoss: 2640.0, takeProfit: 2675.0,
        reasons: ['EMA20 > EMA50 : Uptrend'], decimals: 1, lang: 'bn');
    expect(t, contains('BUY'));
    expect(t, contains('86'));
    expect(t, contains('2650.5'));
    expect(t, contains('guarantee'));
    expect(t, contains('ভাই'));
    expect(t, contains('BUY নিতে পারো'));
  });
  test('english WAIT speech', () {
    final t = buildSpeech(pair: 'EUR/USD', timeframe: '15m', signal: 'WAIT',
        confidence: 55, price: 1.085, stopLoss: 1.08, takeProfit: 1.095,
        reasons: ['RSI 50 neutral'], decimals: 5, lang: 'en');
    expect(t, contains('WAIT'));
    expect(t, contains('do not trade'));
  });
  test('facts has no key material', () {
    final f = buildFacts(pair: 'BTC/USDT', timeframe: '5m', signal: 'DOWN / SELL',
        confidence: 72, price: 97000, stopLoss: 98000, takeProfit: 95000, reasons: ['MACD bearish']);
    expect(f, contains('DOWN / SELL'));
    expect(f.toLowerCase(), isNot(contains('api')));
  });
}
// live update covered in buildLiveUpdate via main flow
