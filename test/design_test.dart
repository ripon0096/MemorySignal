import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:signal_bot/main.dart';

void main() {
  test('ForexPro Figma tokens', () {
    expect(D.bg, const Color(0xFF080D17));
    expect(D.card, const Color(0xFF131E2D));
    expect(D.buy, const Color(0xFF16C784));
    expect(D.sell, const Color(0xFFEA3943));
    expect(D.wait, const Color(0xFFF0B429));
    expect(D.accent, const Color(0xFF4C8DFF));
  });
  test('approx spread by instrument', () {
    expect(approxSpread(symbols[0], 1.085), 0.00012); // EUR/USD
    expect(approxSpread(symbols[6], 2650), 0.35); // XAU/USD
    expect(approxSpread(symbols[2], 155), 0.018); // USD/JPY
  });
}
