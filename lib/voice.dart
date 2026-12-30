import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Voice Analysis service: Android TTS + optional Gemini AI summary.
/// Gemini key is the user's own, stored via Android Keystore channel,
/// never logged, never shown after save.
class VoiceService {
  static const _tts = MethodChannel('memory_signal/tts');
  static const _secure = MethodChannel('memory_signal/secure');

  static Future<bool> speak(String text, String lang) async {
    try {
      return await _tts.invokeMethod<bool>('speak', {'text': text, 'lang': lang}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop() async {
    try {
      await _tts.invokeMethod('stop');
    } catch (_) {}
  }

  static Future<bool> banglaAvailable() async {
    try {
      return await _tts.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> saveGeminiKey(String key) =>
      _secure.invokeMethod('write', {'key': 'gemini_api_key', 'value': key.trim()});

  static Future<String?> geminiKey() async {
    try {
      return await _secure.invokeMethod<String>('read', {'key': 'gemini_api_key'});
    } catch (_) {
      return null;
    }
  }

  static Future<void> deleteGeminiKey() =>
      _secure.invokeMethod('delete', {'key': 'gemini_api_key'});

  /// Ask Gemini for a short spoken summary. Returns null on any failure
  /// (caller falls back to local analysis voice). Key sent only to Google.
  static Future<String?> geminiSummary(String apiKey, String facts, String lang) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent');
      final req = await client.postUrl(uri);
      req.headers.set('Content-Type', 'application/json');
      req.headers.set('x-goog-api-key', apiKey);
      final prompt = lang == 'bn'
          ? 'Tumi ekta forex signal assistant. Nicher analysis facts diye Bangla roman-e 3-4 line-e voice-e bolar moto summary dao. BUY/SELL/WAIT clear bolo, entry stop loss take profit bolo, seshe bolo eta guarantee na demo-te test koro. Facts: $facts'
          : 'You are a forex signal assistant. Using these analysis facts, give a 3-4 sentence spoken summary. State BUY, SELL or WAIT clearly, entry, stop loss, take profit, and end by saying this is not a guarantee, test on demo first. Facts: $facts';
      req.write(jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {'temperature': 0.4, 'maxOutputTokens': 300}
      }));
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) return null;
      final j = jsonDecode(body) as Map<String, dynamic>;
      final text = (((j['candidates'] as List?)?.first as Map?)?['content']
              as Map?)?['parts'] as List?;
      final out = (text?.first as Map?)?['text'] as String?;
      return (out == null || out.trim().isEmpty) ? null : out.trim();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

/// Voice settings persisted in preferences (no secrets here).
class VoicePrefs {
  bool enabled = true;
  bool autoSpeakStrong = true;
  String lang = 'bn'; // 'bn' | 'en'

  static Future<VoicePrefs> load() async {
    final p = await SharedPreferences.getInstance();
    return VoicePrefs()
      ..enabled = p.getBool('voice_enabled') ?? true
      ..autoSpeakStrong = p.getBool('voice_auto_strong') ?? true
      ..lang = p.getString('voice_lang') ?? 'bn';
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('voice_enabled', enabled);
    await p.setBool('voice_auto_strong', autoSpeakStrong);
    await p.setString('voice_lang', lang);
  }
}

/// Build the spoken analysis text (pure function, unit-tested).
String buildSpeech({
  required String pair,
  required String timeframe,
  required String signal, // 'UP / BUY' | 'DOWN / SELL' | 'WAIT'
  required int confidence,
  required double price,
  required double stopLoss,
  required double takeProfit,
  required List<String> reasons,
  required int decimals,
  required String lang,
}) {
  String f(double v) => v.toStringAsFixed(decimals);
  final top = reasons.take(3).join('. ');
  if (lang == 'bn') {
    final dir = signal.contains('BUY')
        ? 'ভাই, এখন BUY নিতে পারো, কারণ উপরের দিকে যাওয়ার signal শক্তিশালী'
        : signal.contains('SELL')
            ? 'ভাই, এখন SELL নিতে পারো, কারণ নিচের দিকে যাওয়ার signal শক্তিশালী'
            : 'ভাই, এখন WAIT করো, এখনই trade নিও না, market পরিষ্কার না';
    return '$pair এর $timeframe chart দেখলাম। $dir। '
        'Confidence $confidence percent। Entry price ${f(price)}। '
        'Stop loss ${f(stopLoss)} বসাবে, take profit ${f(takeProfit)}। '
        'কারণগুলো হলো: $top। '
        'মনে রেখো ভাই, এটা guarantee না, demo তে test করে নিজের broker এ trade করবে।';
  }
  final dir = signal.contains('BUY')
      ? 'BUY, an upward trade signal'
      : signal.contains('SELL')
          ? 'SELL, a downward trade signal'
          : 'WAIT, do not trade now';
  return '$pair, $timeframe chart analysis. Signal: $dir. '
      'Confidence $confidence percent. Entry price ${f(price)}. '
      'Stop loss ${f(stopLoss)}. Take profit ${f(takeProfit)}. '
      'Reasons: $top. Remember, this is not a guarantee. Test on demo first.';
}

/// Facts string sent to Gemini (no secrets, only analysis numbers).
String buildFacts({
  required String pair,
  required String timeframe,
  required String signal,
  required int confidence,
  required double price,
  required double stopLoss,
  required double takeProfit,
  required List<String> reasons,
}) =>
    'Pair $pair, timeframe $timeframe, signal $signal, confidence $confidence%, '
    'entry $price, stop loss $stopLoss, take profit $takeProfit. '
    'Indicators: ${reasons.join('; ')}';

/// Short live-call update spoken when price/signal changes.
String buildLiveUpdate({
  required String pair,
  required String signal,
  required int confidence,
  required double price,
  required double changePct,
  required int decimals,
  required String lang,
}) {
  final pr = price.toStringAsFixed(decimals);
  final ch = changePct.abs().toStringAsFixed(2);
  if (lang == 'bn') {
    final dir = signal.contains('BUY')
        ? 'ভাই, signal এখনো BUY আছে, উপরে যাচ্ছে'
        : signal.contains('SELL')
            ? 'ভাই, signal এখন SELL, নিচে নামছে, সাবধানে'
            : 'ভাই, signal WAIT, এখন trade নিও না';
    return 'Live update। $pair এখন $pr, ${changePct >= 0 ? 'বেড়েছে' : 'কমেছে'} $ch percent। $dir। Confidence $confidence percent।';
  }
  final dir = signal.contains('BUY')
      ? 'Signal is still BUY, moving up'
      : signal.contains('SELL')
          ? 'Signal is SELL now, moving down, be careful'
          : 'Signal is WAIT, do not trade now';
  return 'Live update. $pair is now $pr, ${changePct >= 0 ? 'up' : 'down'} $ch percent. $dir. Confidence $confidence percent.';
}
