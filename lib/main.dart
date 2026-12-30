import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'trading.dart';
import 'voice.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';

void main() => runApp(const SignalApp());

/// ForexPro design tokens (Figma brief 2026-12-30)
class D {
  static const bg = Color(0xFF080D17);
  static const bg2 = Color(0xFF0E1624);
  static const card = Color(0xFF131E2D);
  static const elevated = Color(0xFF192638);
  static const text = Color(0xFFF4F7FB);
  static const sub = Color(0xFF9AA9BA);
  static const muted = Color(0xFF718096);
  static const border = Color(0xFF263447);
  static const buy = Color(0xFF16C784);
  static const sell = Color(0xFFEA3943);
  static const wait = Color(0xFFF0B429);
  static const accent = Color(0xFF4C8DFF);
}


class Candle {
  Candle(this.time, this.open, this.high, this.low, this.close, this.volume);
  final int time;
  final double open, high, low, close, volume;
}

class SymbolDef {
  const SymbolDef(this.label, this.kind, this.code, this.decimals);
  final String label, kind, code;
  final int decimals;
}

const symbols = <SymbolDef>[
  SymbolDef('EUR/USD', 'yahoo', 'EURUSD=X', 5),
  SymbolDef('GBP/USD', 'yahoo', 'GBPUSD=X', 5),
  SymbolDef('USD/JPY', 'yahoo', 'JPY=X', 3),
  SymbolDef('AUD/USD', 'yahoo', 'AUDUSD=X', 5),
  SymbolDef('USD/CAD', 'yahoo', 'CAD=X', 5),
  SymbolDef('GBP/JPY', 'yahoo', 'GBPJPY=X', 3),
  SymbolDef('XAU/USD GOLD', 'yahoo', 'GC=F', 1),
  SymbolDef('BTC/USDT', 'binance', 'BTCUSDT', 1),
  SymbolDef('ETH/USDT', 'binance', 'ETHUSDT', 2),
];
const timeframes = ['1m','5m','15m','30m','1h','4h','1d','1w'];
final selectedSymbol = ValueNotifier<SymbolDef>(symbols.first);

Future<List<Candle>> fetchCandles(SymbolDef s, String tf) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    if (s.kind == 'binance') {
      final uri = Uri.parse(
          'https://data-api.binance.vision/api/v3/klines?symbol=${s.code}&interval=$tf&limit=200');
      final res = await (await client.getUrl(uri)).close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw 'Binance ${res.statusCode}';
      return (jsonDecode(body) as List).map((e) {
        final r = e as List;
        return Candle(r[0] as int, double.parse(r[1]), double.parse(r[2]),
            double.parse(r[3]), double.parse(r[4]), double.parse(r[5]));
      }).toList();
    }
    final interval = tf == '1h' ? '60m' : tf == '4h' ? '60m' : tf == '1w' ? '1wk' : tf;
    final range = tf == '1m' ? '2d' : tf == '5m' ? '5d' : tf == '15m' ? '1mo' : tf == '30m' ? '1mo' : tf == '1h' ? '3mo' : tf == '4h' ? '6mo' : tf == '1w' ? '5y' : '2y';
    final uri = Uri.parse(
        'https://query1.finance.yahoo.com/v8/finance/chart/${Uri.encodeComponent(s.code)}?interval=$interval&range=$range');
    final req = await client.getUrl(uri);
    req.headers.set('User-Agent', 'Mozilla/5.0');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw 'Yahoo ${res.statusCode}';
    final j = jsonDecode(body) as Map<String, dynamic>;
    final result = (j['chart']['result'] as List).first as Map;
    final ts = (result['timestamp'] as List).cast<num>();
    final q = (result['indicators']['quote'] as List).first as Map;
    final o = q['open'] as List, h = q['high'] as List;
    final l = q['low'] as List, c = q['close'] as List;
    final v = q['volume'] as List? ?? [];
    final out = <Candle>[];
    for (var i = 0; i < ts.length; i++) {
      if (o[i] == null || c[i] == null) continue;
      out.add(Candle(ts[i].toInt() * 1000, (o[i] as num).toDouble(),
          (h[i] as num).toDouble(), (l[i] as num).toDouble(),
          (c[i] as num).toDouble(),
          i < v.length && v[i] != null ? (v[i] as num).toDouble() : 0));
    }
    if(tf=='4h'){ final agg=<Candle>[]; for(var i=0;i+3<out.length;i+=4){ final g=out.sublist(i,i+4); agg.add(Candle(g.first.time,g.first.open,g.map((e)=>e.high).reduce(max),g.map((e)=>e.low).reduce(min),g.last.close,g.fold(0.0,(s,e)=>s+e.volume))); } return agg.length>200?agg.sublist(agg.length-200):agg; }
    return out.length > 200 ? out.sublist(out.length - 200) : out;
  } finally {
    client.close(force: true);
  }
}

List<double> ema(List<double> v, int period) {
  final k = 2 / (period + 1);
  final out = <double>[];
  var prev = v.first;
  for (var i = 0; i < v.length; i++) {
    prev = i == 0 ? v[i] : v[i] * k + prev * (1 - k);
    out.add(prev);
  }
  return out;
}

double rsi(List<double> closes, [int period = 14]) {
  if (closes.length <= period) return 50;
  var gain = 0.0, loss = 0.0;
  for (var i = closes.length - period; i < closes.length; i++) {
    final d = closes[i] - closes[i - 1];
    if (d > 0) { gain += d; } else { loss -= d; }
  }
  if (loss == 0) return 100;
  return 100 - 100 / (1 + (gain / period) / (loss / period));
}

double atr(List<Candle> c, [int period = 14]) {
  if (c.length < 2) return 0;
  final start = max(1, c.length - period);
  var sum = 0.0;
  for (var i = start; i < c.length; i++) {
    sum += max(c[i].high - c[i].low,
        max((c[i].high - c[i - 1].close).abs(), (c[i].low - c[i - 1].close).abs()));
  }
  return sum / (c.length - start);
}

class Analysis {
  Analysis(this.score, this.rsiV, this.atrV, this.reasons);
  final int score;
  final double rsiV, atrV;
  final List<String> reasons;
  String get signal => score >= 25 ? 'UP / BUY' : score <= -25 ? 'DOWN / SELL' : 'WAIT';
  int get confidence => min(95, 50 + score.abs() ~/ 2);
}

Analysis analyze(List<Candle> candles) {
  final closes = candles.map((c) => c.close).toList();
  final price = closes.last;
  final e20 = ema(closes, 20).last;
  final e50 = ema(closes, 50).last;
  final e12 = ema(closes, 12), e26 = ema(closes, 26);
  final macdLine = List.generate(closes.length, (i) => e12[i] - e26[i]);
  final hist = macdLine.last - ema(macdLine, 9).last;
  final r = rsi(closes);
  var score = 0;
  final reasons = <String>[];
  if (e20 > e50) { score += 30; reasons.add('EMA20 > EMA50 : Uptrend'); }
  else { score -= 30; reasons.add('EMA20 < EMA50 : Downtrend'); }
  if (price > e20) { score += 15; reasons.add('Price above EMA20'); }
  else { score -= 15; reasons.add('Price below EMA20'); }
  if (hist > 0) { score += 25; reasons.add('MACD bullish'); }
  else { score -= 25; reasons.add('MACD bearish'); }
  if (r > 55 && r < 75) { score += 15; reasons.add('RSI ${r.toStringAsFixed(0)} strong'); }
  else if (r < 45 && r > 25) { score -= 15; reasons.add('RSI ${r.toStringAsFixed(0)} weak'); }
  else if (r >= 75) { score -= 10; reasons.add('RSI ${r.toStringAsFixed(0)} overbought - careful'); }
  else if (r <= 25) { score += 10; reasons.add('RSI ${r.toStringAsFixed(0)} oversold - bounce possible'); }
  else { reasons.add('RSI ${r.toStringAsFixed(0)} neutral'); }
  if (closes.length > 10) {
    final ch = (price - closes[closes.length - 11]) / closes[closes.length - 11];
    if (ch > 0.002) { score += 15; reasons.add('Momentum up ${(ch * 100).toStringAsFixed(2)}%'); }
    else if (ch < -0.002) { score -= 15; reasons.add('Momentum down ${(ch * 100).toStringAsFixed(2)}%'); }
  }

  // Bollinger + SMA + S/R + patterns + SMC heuristics
  final sma20=closes.sublist(max(0,closes.length-20)).reduce((a,b)=>a+b)/min(20,closes.length);
  final sma50=closes.sublist(max(0,closes.length-50)).reduce((a,b)=>a+b)/min(50,closes.length);
  reasons.add('SMA20 ${sma20.toStringAsFixed(4)} / SMA50 ${sma50.toStringAsFixed(4)} ${sma20>sma50?"bullish":"bearish"}');
  final mean=sma20; final sd=sqrt(closes.sublist(max(0,closes.length-20)).map((e)=>(e-mean)*(e-mean)).reduce((a,b)=>a+b)/min(20,closes.length));
  reasons.add('Bollinger Upper ${(mean+2*sd).toStringAsFixed(4)} Lower ${(mean-2*sd).toStringAsFixed(4)}');
  if(price>mean+2*sd){score-=5;reasons.add('Price above Bollinger upper - overextended');}
  if(price<mean-2*sd){score+=5;reasons.add('Price below Bollinger lower - oversold zone');}
  final recent=candles.sublist(max(0,candles.length-50));
  final sup=recent.map((e)=>e.low).reduce(min); final res=recent.map((e)=>e.high).reduce(max);
  reasons.add('Support ${sup.toStringAsFixed(4)} / Resistance ${res.toStringAsFixed(4)}');
  final last=candles.last; final body=(last.close-last.open).abs(); final rangeC=last.high-last.low;
  if(rangeC>0 && body/rangeC<0.1) reasons.add('Candlestick: Doji (indecision)');
  else if(last.close>last.open && (min(last.open,last.close)-last.low)>body*2) reasons.add('Candlestick: Bullish Hammer');
  else if(last.close<last.open && (last.high-max(last.open,last.close))>body*2) reasons.add('Candlestick: Shooting Star');
  else if(candles.length>1 && candles[candles.length-2].close<candles[candles.length-2].open && last.close>last.open && last.close>candles[candles.length-2].open) reasons.add('Candlestick: Bullish Engulfing');
  else if(candles.length>1 && candles[candles.length-2].close>candles[candles.length-2].open && last.close<last.open && last.close<candles[candles.length-2].open) reasons.add('Candlestick: Bearish Engulfing');
  // SMC: BOS, FVG, Order Block (heuristic)
  if(candles.length>20){
    final prevHigh=candles.sublist(candles.length-20,candles.length-5).map((e)=>e.high).reduce(max);
    final prevLow=candles.sublist(candles.length-20,candles.length-5).map((e)=>e.low).reduce(min);
    if(price>prevHigh){score+=10;reasons.add('SMC: Bullish BOS (break of structure)');}
    if(price<prevLow){score-=10;reasons.add('SMC: Bearish BOS (break of structure)');}
    final a3=candles[candles.length-3];
    if(last.low>a3.high) reasons.add('SMC: Bullish FVG gap below price');
    if(last.high<a3.low) reasons.add('SMC: Bearish FVG gap above price');
    reasons.add('SMC Order Block zone: ${prevLow.toStringAsFixed(4)} - ${prevHigh.toStringAsFixed(4)}');
  }
  // ADX (simplified directional movement)
  if(candles.length>28){ var pdm=0.0,mdm=0.0,tr=0.0; for(var i=candles.length-14;i<candles.length;i++){ final up=candles[i].high-candles[i-1].high; final dn=candles[i-1].low-candles[i].low; if(up>dn&&up>0)pdm+=up; if(dn>up&&dn>0)mdm+=dn; tr+=max(candles[i].high-candles[i].low,max((candles[i].high-candles[i-1].close).abs(),(candles[i].low-candles[i-1].close).abs())); } final adx=tr==0?0:((pdm-mdm).abs()/tr*100); reasons.add('ADX ${adx.toStringAsFixed(0)} ${adx>25?"strong trend":"weak/range"}'); if(adx>25) score+= (e20>e50?5:-5); }
  reasons.add('EMA200 trend: ${price>ema(closes,200).last?"above (bullish)":"below (bearish)"}');
  return Analysis(score.clamp(-100, 100), r, atr(candles), reasons);
}

class SignalApp extends StatelessWidget {
  const SignalApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Memory Signal',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true).copyWith(
          scaffoldBackgroundColor: D.bg,
          colorScheme: const ColorScheme.dark(
              primary: D.accent, surface: D.card, onSurface: D.text),
          textTheme: ThemeData.dark().textTheme.apply(
              bodyColor: D.text, displayColor: D.text,
              fontFamilyFallback: const ['Inter', 'Roboto']),
          appBarTheme: const AppBarTheme(
              backgroundColor: D.bg, foregroundColor: D.text, elevation: 0),
          cardTheme: CardThemeData(
              color: D.card, elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: D.border))),
          navigationBarTheme: const NavigationBarThemeData(
              backgroundColor: D.bg2, indicatorColor: D.elevated,
              labelTextStyle: WidgetStatePropertyAll(
                  TextStyle(fontSize: 11, color: D.sub))),
          filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
              backgroundColor: D.accent, foregroundColor: Colors.white,
              minimumSize: const Size(0, 50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)))),
          inputDecorationTheme: InputDecorationTheme(
              filled: true, fillColor: D.bg2,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: D.border))),
        ),
        home: const SplashPage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  SymbolDef symbol = selectedSymbol.value;
  String tf = '1h';
  List<Candle>? candles;
  Analysis? analysis;
  Map<String, Analysis> multiTf = {};
  String? error;
  bool loading = true;
  DateTime? updated;
  Timer? timer;
  List<Map<String,dynamic>> scan=[];
  bool scanning=false;
  bool alertsOn=true;
  String? lastAlertKey;
  List<Map<String,dynamic>> history=[];
  VoicePrefs voicePrefs=VoicePrefs();
  String? _lastSpokenKey;
  String? aiSummary;
  bool aiLoading=false;
  bool liveVoice=false;
  double lot=0.01;
  String? _lastLiveKey;

  @override
  void initState() {
    super.initState();
    selectedSymbol.addListener(_onSymbol);
    load(); scanAll(); _loadHistory(); VoicePrefs.load().then((v){voicePrefs=v; if(mounted)setState((){});});
    timer = Timer.periodic(const Duration(seconds: 60), (_) => load(silent: true));
  }

  void _onSymbol(){ if(selectedSymbol.value!=symbol){ setState(()=>symbol=selectedSymbol.value); load(); } }
  @override
  void dispose() { timer?.cancel(); selectedSymbol.removeListener(_onSymbol); super.dispose(); }

  Future<void> load({bool silent = false}) async {
    if (!silent && mounted) setState(() => loading = true);
    try {
      final results = await Future.wait(timeframes.map((t) => fetchCandles(symbol, t)));
      final idx = timeframes.indexOf(tf);
      if (!mounted) return;
      setState(() {
        candles = results[idx];
        analysis = analyze(results[idx]);
        multiTf = {for (var i = 0; i < timeframes.length; i++) timeframes[i]: analyze(results[i])};
        error = null; loading = false; updated = DateTime.now();
      });
      _maybeAutoSpeak(); _liveUpdate();
    } catch (e) {
      if (!mounted) return;
      setState(() { error = 'Data load failed: $e\nInternet check kore abar try koro.'; loading = false; });
    }
  }


  Future<void> _loadHistory() async {
    final p=await SharedPreferences.getInstance();
    final raw=p.getString('signal_history');
    if(raw!=null) history=(jsonDecode(raw) as List).cast<Map<String,dynamic>>();
    alertsOn=p.getBool('alerts_on')??true;
    if(mounted) setState((){});
  }
  Future<void> _saveHistory() async {
    final p=await SharedPreferences.getInstance();
    await p.setString('signal_history',jsonEncode(history.take(100).toList()));
    await p.setBool('alerts_on',alertsOn);
  }
  int _tfMinutes(String t)=>t=='1m'?1:t=='5m'?5:t=='15m'?15:t=='30m'?30:t=='1h'?60:t=='4h'?240:1440;
  String _speechText(Analysis a,double price)=>buildSpeech(pair:symbol.label,timeframe:tf,signal:a.signal,confidence:a.confidence,price:price,
    stopLoss:a.score<=-25?price+a.atrV*1.5:price-a.atrV*1.5,takeProfit:a.score<=-25?price-a.atrV*3:price+a.atrV*3,
    reasons:a.reasons,decimals:symbol.decimals,lang:voicePrefs.lang);
  Future<void> speakAnalysis() async {
    final a=analysis; final price=candles?.last.close;
    if(a==null||price==null) return;
    final ok=await VoiceService.speak(_speechText(a,price),voicePrefs.lang);
    if(!ok && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Voice cholche na - phone-e TTS engine check koro')));
  }
  void _maybeAutoSpeak(){
    final a=analysis; final price=candles?.last.close;
    if(a==null||price==null||!voicePrefs.enabled||!voicePrefs.autoSpeakStrong) return;
    if(a.confidence<70||a.signal.contains('WAIT')) return;
    final key='${symbol.label}-$tf-${a.signal}';
    if(key==_lastSpokenKey) return;
    _lastSpokenKey=key;
    VoiceService.speak(_speechText(a,price),voicePrefs.lang);
  }
  void _liveUpdate(){
    if(!liveVoice) return;
    final a=analysis; final price=candles?.last.close;
    if(a==null||price==null||candles!.length<2) return;
    final prev=candles![candles!.length-2].close;
    final ch=prev==0?0.0:(price-prev)/prev*100;
    final key='${symbol.label}-${a.signal}-${a.confidence}-${price.toStringAsFixed(symbol.decimals)}';
    if(key==_lastLiveKey) return;
    _lastLiveKey=key;
    VoiceService.speak(buildLiveUpdate(pair:symbol.label,signal:a.signal,confidence:a.confidence,price:price,changePct:ch,decimals:symbol.decimals,lang:voicePrefs.lang),voicePrefs.lang);
  }
  Future<void> aiVoiceSummary() async {
    final a=analysis; final price=candles?.last.close;
    if(a==null||price==null) return;
    setState(()=>aiLoading=true);
    final key=await VoiceService.geminiKey();
    String? text;
    if(key!=null&&key.isNotEmpty){
      text=await VoiceService.geminiSummary(key,buildFacts(pair:symbol.label,timeframe:tf,signal:a.signal,confidence:a.confidence,price:price,
        stopLoss:a.score<=-25?price+a.atrV*1.5:price-a.atrV*1.5,takeProfit:a.score<=-25?price-a.atrV*3:price+a.atrV*3,reasons:a.reasons),voicePrefs.lang);
    }
    if(!mounted) return;
    setState((){aiLoading=false; aiSummary=text;});
    if(text!=null){ VoiceService.speak(text,voicePrefs.lang); }
    else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(key==null?'Gemini key nai - Profile-e key bosao. Local voice bolchi.':'Gemini fail - local voice bolchi.')));
      speakAnalysis();
    }
  }
  Future<void> scanAll() async {
    if(scanning) return; scanning=true;
    final out=<Map<String,dynamic>>[];
    for(final s in symbols){
      try{
        final c=await fetchCandles(s,tf); final a=analyze(c);
        out.add({'label':s.label,'price':c.last.close,'score':a.score,'signal':a.signal,'conf':a.confidence,'rsi':a.rsiV});
      }catch(_){}
    }
    out.sort((x,y)=>(y['score'] as int).abs().compareTo((x['score'] as int).abs()));
    // evaluate history
    final now=DateTime.now().millisecondsSinceEpoch;
    for(final h in history){
      if(h['result']=='pending' && now-(h['time'] as int) > _tfMinutes(h['tf'])*60000){
        final match=out.where((e)=>e['label']==h['label']);
        if(match.isNotEmpty){
          final cur=match.first['price'] as double; final entry=h['entry'] as double;
          final win=h['signal'].toString().contains('UP')?cur>entry:cur<entry;
          h['result']=win?'WIN':'LOSS'; h['exit']=cur;
        }
      }
    }
    // record best strong signal max once per hour per pair
    if(out.isNotEmpty && (out.first['conf'] as int)>=70 && !(out.first['signal'] as String).contains('WAIT')){
      final b=out.first;
      final exists=history.any((h)=>h['label']==b['label'] && now-(h['time'] as int)<3600000);
      if(!exists){
        history.insert(0,{'label':b['label'],'signal':b['signal'],'conf':b['conf'],'entry':b['price'],'tf':tf,'time':now,'result':'pending'});
        if(alertsOn){
          final key='${b['label']}-${b['signal']}';
          if(key!=lastAlertKey){ lastAlertKey=key; HapticFeedback.heavyImpact();
            if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('🔔 Strong Signal: ${b['label']} ${b['signal']} ${b['conf']}%')));
          }
        }
      }
    }
    await _saveHistory();
    scanning=false;
    if(mounted) setState(()=>scan=out);
  }
  String fmt(double v) => v.toStringAsFixed(symbol.decimals);
  Future<void> _demoTrade(String side, double price) async {
    final amount = lot * 10000;
    final ok = await showDialog<bool>(context: context, builder: (_) => AlertDialog(
      title: Text('Demo $side ${symbol.label}'),
      content: Text('Lot $lot • Amount ~\$${amount.toStringAsFixed(0)} • Price ${fmt(price)}\nEta demo, real taka na.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text('Demo $side'))]));
    if (ok != true || !mounted) return;
    final p = await SharedPreferences.getInstance();
    var balance = p.getDouble('paper_balance') ?? 10000;
    if (amount > balance) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Demo balance kom — lot komao ba Portfolio theke reset koro')));
      return;
    }
    final raw = p.getString('paper_positions');
    final positions = raw == null ? <dynamic>[] : jsonDecode(raw) as List;
    balance -= amount;
    positions.insert(0, {'symbol': symbol.label, 'side': side, 'qty': amount / price,
      'entry': price, 'time': DateTime.now().millisecondsSinceEpoch, 'exit': null, 'closed': false});
    await p.setDouble('paper_balance', balance);
    await p.setString('paper_positions', jsonEncode(positions));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Demo $side opened • Portfolio-te dekho')));
  }

  @override
  Widget build(BuildContext context) {
    final a = analysis;
    final price = candles?.last.close;
    final prev = candles != null && candles!.length > 1 ? candles![candles!.length - 2].close : price;
    final change = (price != null && prev != null && prev != 0) ? (price - prev) / prev * 100 : 0.0;
    final up = a != null && a.score >= 25;
    final down = a != null && a.score <= -25;
    final sigColor = up ? const Color(0xFF16C784) : down ? const Color(0xFFEA3943) : const Color(0xFFF0B429);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF080D17),
        title: const Text('Chart & Trade', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
        actions: [IconButton(onPressed: () => load(), icon: const Icon(Icons.refresh), tooltip: 'Refresh')],
      ),
      body: RefreshIndicator(
        onRefresh: load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final s in symbols)
              Padding(padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(label: Text(s.label), selected: s == symbol,
                    onSelected: (_) { setState(() => symbol = s); load(); })),
          ])),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [for (final t in timeframes) ButtonSegment(value: t, label: Text(t))],
            selected: {tf},
            onSelectionChanged: (v) { setState(() => tf = v.first); load(); },
          ),
          const SizedBox(height: 16),
          if (loading && candles == null)
            const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
          else if (error != null && candles == null)
            Padding(padding: const EdgeInsets.all(24), child: Column(children: [
              const Icon(Icons.cloud_off, size: 48, color: Colors.white54),
              const SizedBox(height: 12),
              Text(error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => load(), child: const Text('Retry')),
            ]))
          else if (a != null && price != null) ...[
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(fmt(price), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
              const SizedBox(width: 10),
              Padding(padding: const EdgeInsets.only(bottom: 6),
                child: Text('${change >= 0 ? '+' : ''}${change.toStringAsFixed(2)}%',
                    style: TextStyle(color: change >= 0 ? const Color(0xFF16C784) : const Color(0xFFEA3943), fontWeight: FontWeight.w700))),
              const Spacer(),
              Text(updated == null ? '' : 'Updated ${updated!.hour.toString().padLeft(2, '0')}:${updated!.minute.toString().padLeft(2, '0')}:${updated!.second.toString().padLeft(2, '0')}',
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ]),
            const SizedBox(height: 12),
            Container(height: 240,
              decoration: BoxDecoration(color: const Color(0xFF131E2D), borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.all(10),
              child: CustomPaint(
                painter: CandlePainter(candles!.length > 60 ? candles!.sublist(candles!.length - 60) : candles!),
                size: Size.infinite)),
            const SizedBox(height: 10),
            Row(children:[Expanded(child:_MiniPanel(title:'RSI 14',value:a.rsiV.toStringAsFixed(0),series:_rsiSeries(candles!),color:Colors.cyan)),const SizedBox(width:10),Expanded(child:_MiniPanel(title:'MACD Hist',value:'',series:_macdSeries(candles!),color:Colors.purpleAccent))]),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(color: const Color(0xFF131E2D), borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: sigColor.withValues(alpha: .5))),
              padding: const EdgeInsets.all(18),
              child: Column(children: [
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(up ? Icons.trending_up : down ? Icons.trending_down : Icons.pause_circle_outline, color: sigColor, size: 34),
                  const SizedBox(width: 10),
                  Text(a.signal, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: sigColor)),
                ]),
                const SizedBox(height: 6),
                Text('Strength ${a.confidence>=80?'STRONG':a.confidence>=65?'MEDIUM':'WEAK'}  •  Confidence ${a.confidence}%  •  Score ${a.score}', style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 10),
                _Gauge(a.score),
                const SizedBox(height: 14),
                LinearProgressIndicator(value: a.confidence / 100, color: sigColor,
                    backgroundColor: Colors.white12, minHeight: 8, borderRadius: BorderRadius.circular(8)),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  _Level('ENTRY', fmt(price), Colors.white),
                  _Level('STOP LOSS', fmt(down ? price + a.atrV * 1.5 : price - a.atrV * 1.5), const Color(0xFFEA3943)),
                  _Level('TP1', fmt(down ? price - a.atrV * 1.5 : price + a.atrV * 1.5), const Color(0xFF16C784)),
                  _Level('TP2', fmt(down ? price - a.atrV * 3 : price + a.atrV * 3), const Color(0xFF16C784)),
                  _Level('TP3', fmt(down ? price - a.atrV * 4.5 : price + a.atrV * 4.5), const Color(0xFF16C784)),
                  _Level('R:R', '1:2', const Color(0xFFF0B429)),
                ]),
              ]),
            ),

            const SizedBox(height: 14),
            Container(padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: D.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: D.border)),
              child: Column(children: [
                Row(children: [const Text('Lot size', style: TextStyle(color: D.sub, fontWeight: FontWeight.w700)), const Spacer(),
                  for (final l in [0.01, 0.05, 0.1, 0.5, 1.0])
                    Padding(padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(label: Text('$l'), selected: lot == l, selectedColor: D.accent,
                        backgroundColor: D.bg2, side: const BorderSide(color: D.border),
                        labelStyle: TextStyle(color: lot == l ? Colors.white : D.sub, fontWeight: FontWeight.w800),
                        onSelected: (_) => setState(() => lot = l)))]),
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerLeft, child: Text('SL ${fmt(down ? price + a.atrV * 1.5 : price - a.atrV * 1.5)} • TP ${fmt(down ? price - a.atrV * 3 : price + a.atrV * 3)} • Demo amount ~\$${(lot * 10000).toStringAsFixed(0)}', style: const TextStyle(color: D.muted, fontSize: 12))),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: FilledButton(onPressed: () => _demoTrade('SELL', price),
                    style: FilledButton.styleFrom(backgroundColor: D.sell, minimumSize: const Size(0, 54)),
                    child: Text('SELL\n${fmt(price - approxSpread(symbol, price) / 2)}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900)))),
                  const SizedBox(width: 10),
                  Expanded(child: FilledButton(onPressed: () => _demoTrade('BUY', price),
                    style: FilledButton.styleFrom(backgroundColor: D.buy, minimumSize: const Size(0, 54)),
                    child: Text('BUY\n${fmt(price + approxSpread(symbol, price) / 2)}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900)))),
                ]),
                const SizedBox(height: 6),
                const Text('Demo trade only — real order jabe na', style: TextStyle(color: D.muted, fontSize: 11)),
              ])),
            const SizedBox(height: 14),
            Row(children:[
              Expanded(child:FilledButton.icon(onPressed:speakAnalysis,style:FilledButton.styleFrom(backgroundColor:D.accent,foregroundColor:Colors.white),icon:const Icon(Icons.volume_up),label:const Text('Voice Analysis',style:TextStyle(fontWeight:FontWeight.w900)))),
              const SizedBox(width:10),
              Expanded(child:OutlinedButton.icon(onPressed:aiLoading?null:aiVoiceSummary,icon:aiLoading?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.auto_awesome),label:const Text('Gemini AI Voice'))),
              IconButton(onPressed:VoiceService.stop,icon:const Icon(Icons.stop_circle_outlined),tooltip:'Stop voice'),
            ]),
            Row(children:[
              Expanded(child:OutlinedButton.icon(
                onPressed:(){ setState(()=>liveVoice=!liveVoice); if(liveVoice){ _lastLiveKey=null; VoiceService.speak(voicePrefs.lang=='bn'?'ভাই, live voice চালু হলো। Price আর signal বদলালেই আমি বলে দেবো।':'Live voice is on. I will announce price and signal changes.',voicePrefs.lang); _liveUpdate(); } else { VoiceService.stop(); } },
                style:OutlinedButton.styleFrom(foregroundColor:liveVoice?const Color(0xFF16C784):Colors.white70,side:BorderSide(color:liveVoice?const Color(0xFF16C784):Colors.white24)),
                icon:Icon(liveVoice?Icons.pause_circle_filled:Icons.play_circle_fill),
                label:Text(liveVoice?'Live Voice ON - Pause':'Live Voice Start (call style)'))),
            ]),
            const SizedBox(height:8),
            if(aiSummary!=null) Container(margin:const EdgeInsets.only(top:10),padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:const Color(0xFF131E2D),borderRadius:BorderRadius.circular(12),border:Border.all(color:const Color(0xFF4C8DFF).withValues(alpha:.4))),child:Text('🤖 $aiSummary',style:const TextStyle(height:1.45))),
            const SizedBox(height: 16),
            const Text('Multi-Timeframe Analysis', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Container(decoration: BoxDecoration(color: const Color(0xFF131E2D), borderRadius: BorderRadius.circular(12)),
              child: Column(children: [
                for (final t in timeframes)
                  if (multiTf[t] != null)
                    ListTile(dense: true,
                      leading: SizedBox(width: 36, child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800))),
                      title: Text(multiTf[t]!.signal, style: TextStyle(fontWeight: FontWeight.w700,
                          color: multiTf[t]!.score >= 25 ? const Color(0xFF16C784)
                              : multiTf[t]!.score <= -25 ? const Color(0xFFEA3943) : const Color(0xFFF0B429))),
                      trailing: Text('RSI ${multiTf[t]!.rsiV.toStringAsFixed(0)}  •  ${multiTf[t]!.confidence}%')),
              ])),
            const SizedBox(height: 16),
            const Text('Why this signal?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final r in a.reasons)
              Padding(padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  const Icon(Icons.check_circle_outline, size: 18, color: Color(0xFF4C8DFF)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(r)),
                ])),
            const SizedBox(height: 20),

            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween,children:[
              const Text('🏆 Best Signals (All Pairs Scan)',style:TextStyle(fontSize:17,fontWeight:FontWeight.w700)),
              IconButton(onPressed:scanAll,icon:const Icon(Icons.radar),tooltip:'Scan all pairs'),
            ]),
            if(scan.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('Scanning all pairs...'))
            else Container(decoration:BoxDecoration(color:const Color(0xFF131E2D),borderRadius:BorderRadius.circular(12)),
              child:Column(children:[for(var i=0;i<scan.length;i++) ListTile(dense:true,
                leading:Text('#${i+1}',style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF4C8DFF))),
                title:Text('${scan[i]['label']}  ${scan[i]['signal']}',style:TextStyle(fontWeight:FontWeight.w700,color:(scan[i]['score'] as int)>=25?const Color(0xFF16C784):(scan[i]['score'] as int)<=-25?const Color(0xFFEA3943):const Color(0xFFF0B429))),
                trailing:Text('${scan[i]['conf']}%  RSI ${(scan[i]['rsi'] as double).toStringAsFixed(0)}'),
                onTap:(){setState(()=>symbol=symbols.firstWhere((s)=>s.label==scan[i]['label']));load();},
              )])),
            const SizedBox(height:16),
            SwitchListTile(title:const Text('🔔 Strong Signal Alerts'),subtitle:const Text('Confidence 70%+ hole alert + vibration'),value:alertsOn,onChanged:(v){setState(()=>alertsOn=v);_saveHistory();}),
            const SizedBox(height:8),
            Builder(builder:(context){
              final done=history.where((h)=>h['result']!='pending').toList();
              final wins=done.where((h)=>h['result']=='WIN').length;
              final acc=done.isEmpty?0:(wins/done.length*100);
              return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('📊 Signal History & Accuracy',style:const TextStyle(fontSize:17,fontWeight:FontWeight.w700)),
                const SizedBox(height:8),
                Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFF131E2D),borderRadius:BorderRadius.circular(12)),
                  child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(done.isEmpty?'Accuracy: data jomche... (signal expire hole WIN/LOSS hobe)':'Accuracy: ${acc.toStringAsFixed(0)}%  ($wins/${done.length} WIN)  •  Pending: ${history.length-done.length}',style:const TextStyle(fontWeight:FontWeight.w800)),
                    const SizedBox(height:8),
                    if(history.isEmpty) const Text('Ekhono strong signal history nai. Scan cholche.')
                    else for(final h in history.take(10)) Padding(padding:const EdgeInsets.symmetric(vertical:3),
                      child:Text('${h['label']} ${h['signal']} ${h['conf']}% @ ${h['entry']}  →  ${h['result']}',style:TextStyle(color:h['result']=='WIN'?Colors.green:h['result']=='LOSS'?Colors.red:const Color(0xFFF0B429)))),
                  ])),
              ]);
            }),
            const SizedBox(height:20),

            const SizedBox(height:16),
            const Text('⭐ Favorites & Sessions',style:TextStyle(fontSize:17,fontWeight:FontWeight.w700)),
            const SizedBox(height:8),
            Wrap(spacing:8,children:[for(final s in symbols.take(7)) ActionChip(label:Text('⭐ ${s.label}'),onPressed:(){setState(()=>symbol=s);load();})]),
            const SizedBox(height:8),
            Text('Sessions (BD time approx): Asia 5am-2pm • London 1pm-10pm • New York 6pm-3am • Overlap London+NY best liquidity',style:const TextStyle(color:Colors.white70)),
            const SizedBox(height:16),
            const Text('🧮 Risk Calculator',style:TextStyle(fontSize:17,fontWeight:FontWeight.w700)),
            const SizedBox(height:8),
            _RiskCalc(price:price,atr:a.atrV),
            const SizedBox(height:20),
            TradingPanel(symbolLabel: symbol.label, price: price),
            const SizedBox(height: 20),
            Container(padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFF192638), borderRadius: BorderRadius.circular(12)),
              child: const Text(
                '⚠️ Risk Warning: Eta signal/analysis app, profit guarantee na. '
                'Forex/Crypto te loss hote pare. Eta sudhu analysis/signal app - '
                'trade nijer broker/exchange account-e nije korba. API key lagbe na.',
                style: TextStyle(color: Color(0xFFF0B429), height: 1.4))),
          ],
        ]),
      ),
    );
  }
}


class _RiskCalc extends StatefulWidget{const _RiskCalc({required this.price,required this.atr});final double price,atr;@override State<_RiskCalc> createState()=>_RiskCalcState();}
class _RiskCalcState extends State<_RiskCalc>{final bal=TextEditingController(text:'1000');final risk=TextEditingController(text:'1');
@override Widget build(BuildContext context){final b=double.tryParse(bal.text)??0;final r=double.tryParse(risk.text)??0;final riskAmt=b*r/100;final slDist=widget.atr*1.5;final lots=slDist>0?riskAmt/(slDist*100000):0;
return Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFF131E2D),borderRadius:BorderRadius.circular(12)),child:Column(children:[
Row(children:[Expanded(child:TextField(controller:bal,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Balance USD',border:OutlineInputBorder()),onChanged:(_)=>setState((){}))),const SizedBox(width:10),Expanded(child:TextField(controller:risk,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Risk %',border:OutlineInputBorder()),onChanged:(_)=>setState((){})))]),
const SizedBox(height:10),Text('Risk Amount: USD ${riskAmt.toStringAsFixed(2)}  •  SL Distance: ${slDist.toStringAsFixed(5)}  •  Suggested Lot (approx): ${lots.toStringAsFixed(3)}',style:const TextStyle(fontWeight:FontWeight.w700))]));}}
class _Level extends StatelessWidget {
  const _Level(this.label, this.value, this.color);
  final String label, value;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(children: [
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.white54)),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color)),
      ]);
}

class CandlePainter extends CustomPainter {
  CandlePainter(this.candles);
  final List<Candle> candles;
  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty) return;
    var hi = candles.first.high, lo = candles.first.low;
    for (final c in candles) { hi = max(hi, c.high); lo = min(lo, c.low); }
    final range = (hi - lo) == 0 ? 1.0 : hi - lo;
    double y(double p) => size.height - (p - lo) / range * size.height;
    final w = size.width / candles.length;
    final grid = Paint()..color = Colors.white.withValues(alpha: .06);
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(Offset(0, size.height * i / 4), Offset(size.width, size.height * i / 4), grid);
    }
    for (var i = 0; i < candles.length; i++) {
      final c = candles[i];
      final paint = Paint()..color = c.close >= c.open ? const Color(0xFF16C784) : const Color(0xFFEA3943);
      final cx = i * w + w / 2;
      canvas.drawLine(Offset(cx, y(c.high)), Offset(cx, y(c.low)), paint..strokeWidth = 1);
      final top = y(max(c.open, c.close));
      final bottom = y(min(c.open, c.close));
      canvas.drawRect(Rect.fromLTRB(cx - w * 0.32, top, cx + w * 0.32, max(bottom, top + 1.5)), paint);
    }
    final e = ema(candles.map((c) => c.close).toList(), 20);
    final line = Paint()..color = const Color(0xFF4C8DFF)..strokeWidth = 1.6..style = PaintingStyle.stroke;
    final path = Path();
    for (var i = 0; i < e.length; i++) {
      final x = i * w + w / 2;
      if (i == 0) { path.moveTo(x, y(e[i])); } else { path.lineTo(x, y(e[i])); }
    }
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(CandlePainter old) => old.candles != candles;
}

// ===== v4 Professional Terminal Shell =====
List<double> _rsiSeries(List<Candle> c){ final closes=c.map((e)=>e.close).toList(); return [for(var i=15;i<closes.length;i++) rsi(closes.sublist(0,i+1))]; }
List<double> _macdSeries(List<Candle> c){ final closes=c.map((e)=>e.close).toList(); final e12=ema(closes,12),e26=ema(closes,26); final line=[for(var i=0;i<closes.length;i++)e12[i]-e26[i]]; final sig=ema(line,9); return [for(var i=0;i<line.length;i++)line[i]-sig[i]]; }
class _MiniPanel extends StatelessWidget{ const _MiniPanel({required this.title,required this.value,required this.series,required this.color}); final String title,value; final List<double> series; final Color color;
 @override Widget build(BuildContext context)=>Container(height:84,padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:const Color(0xFF131E2D),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('$title $value',style:TextStyle(fontWeight:FontWeight.w800,color:color,fontSize:12)),Expanded(child:CustomPaint(painter:_LinePainter(series,color),size:Size.infinite))])); }
class _LinePainter extends CustomPainter{ _LinePainter(this.v,this.color); final List<double> v; final Color color;
 @override void paint(Canvas canvas,Size size){ if(v.length<2)return; var hi=v.reduce(max),lo=v.reduce(min); if(hi==lo){hi+=1;lo-=1;} final path=Path(); for(var i=0;i<v.length;i++){ final x=size.width*i/(v.length-1); final y=size.height-(v[i]-lo)/(hi-lo)*size.height; i==0?path.moveTo(x,y):path.lineTo(x,y);} canvas.drawPath(path,Paint()..color=color..strokeWidth=1.6..style=PaintingStyle.stroke); }
 @override bool shouldRepaint(_LinePainter o)=>o.v!=v; }


class _Spark extends StatelessWidget{ const _Spark(this.v,this.color); final List<double> v; final Color color;
 @override Widget build(BuildContext context)=>SizedBox(width:64,height:28,child:CustomPaint(painter:_LinePainter(v,color))); }
class _Gauge extends StatelessWidget{ const _Gauge(this.score); final int score;
 @override Widget build(BuildContext context){ final label=score>=60?'Strong Buy':score>=25?'Buy':score<=-60?'Strong Sell':score<=-25?'Sell':'Neutral / WAIT';
  final col=sigCol(score);
  return Column(children:[SizedBox(width:190,height:104,child:CustomPaint(painter:_GaugePainter(score,col))),
   Text(label,style:TextStyle(fontSize:17,fontWeight:FontWeight.w900,color:col)),
   const Text('Signal gauge • score -100 to +100',style:TextStyle(fontSize:11,color:D.muted))]); } }
class _GaugePainter extends CustomPainter{ _GaugePainter(this.score,this.color); final int score; final Color color;
 @override void paint(Canvas canvas,Size size){ final rect=Rect.fromLTWH(8,8,size.width-16,(size.height-8)*2);
  final bg=Paint()..color=D.border..strokeWidth=13..style=PaintingStyle.stroke..strokeCap=StrokeCap.round;
  canvas.drawArc(rect,3.14159,3.14159,false,bg);
  final fg=Paint()..color=color..strokeWidth=13..style=PaintingStyle.stroke..strokeCap=StrokeCap.round;
  canvas.drawArc(rect,3.14159,3.14159*(score+100)/200,false,fg);
  final cx=size.width/2, cy=size.height-4; final ang=3.14159+3.14159*(score+100)/200;
  canvas.drawLine(Offset(cx,cy),Offset(cx+62*cos(ang),cy+62*sin(ang)),Paint()..color=D.text..strokeWidth=3..strokeCap=StrokeCap.round);
  canvas.drawCircle(Offset(cx,cy),6,Paint()..color=D.text); }
 @override bool shouldRepaint(_GaugePainter o)=>o.score!=score; }

class SplashPage extends StatefulWidget{ const SplashPage({super.key}); @override State<SplashPage> createState()=>_SplashState(); }
class _SplashState extends State<SplashPage>{ @override void initState(){super.initState(); Future.delayed(const Duration(milliseconds:1400),(){ if(mounted) Navigator.pushReplacement(context,MaterialPageRoute(builder:(_)=>const TerminalShell())); });}
 @override Widget build(BuildContext context)=>Scaffold(body:Center(child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[Container(width:92,height:92,decoration:BoxDecoration(color:const Color(0xFF131E2D),borderRadius:BorderRadius.circular(24),border:Border.all(color:const Color(0xFF4C8DFF))),child:const Icon(Icons.candlestick_chart,size:52,color:Color(0xFF4C8DFF))),const SizedBox(height:20),const Text('MEMORY SIGNAL',style:TextStyle(fontSize:26,fontWeight:FontWeight.w900,letterSpacing:2)),const Text('ForexPro Trading Terminal',style:TextStyle(color:Colors.white60)),const SizedBox(height:24),const CircularProgressIndicator(color:Color(0xFF4C8DFF))]))); }

class TerminalShell extends StatefulWidget{ const TerminalShell({super.key}); @override State<TerminalShell> createState()=>_ShellState(); }
class _ShellState extends State<TerminalShell>{ int tab=0;
 void openPair(SymbolDef s){ selectedSymbol.value=s; setState(()=>tab=2); }
 @override Widget build(BuildContext context){
  final pages=[DashboardPage(onPair:openPair),MarketsPage(onPair:openPair),const HomePage(),const NewsPage(),const ProfilePage()];
  return Scaffold(body:IndexedStack(index:tab,children:pages),bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(i)=>setState(()=>tab=i),backgroundColor:const Color(0xFF0E1624),destinations:const[
   NavigationDestination(icon:Icon(Icons.dashboard_outlined),selectedIcon:Icon(Icons.dashboard),label:'Home'),
   NavigationDestination(icon:Icon(Icons.show_chart),label:'Markets'),
   NavigationDestination(icon:Icon(Icons.analytics_outlined),selectedIcon:Icon(Icons.analytics),label:'Analysis'),
   NavigationDestination(icon:Icon(Icons.newspaper_outlined),selectedIcon:Icon(Icons.newspaper),label:'News'),
   NavigationDestination(icon:Icon(Icons.person_outline),selectedIcon:Icon(Icons.person),label:'Profile'),
  ])); } }

Future<List<Map<String,dynamic>>> scanPairs(String tf) async {
 final out=<Map<String,dynamic>>[];
 for(final s in symbols){ try{ final c=await fetchCandles(s,tf); final a=analyze(c); final prev=c.length>1?c[c.length-2].close:c.last.close;
  out.add({'def':s,'label':s.label,'price':c.last.close,'change':prev==0?0:(c.last.close-prev)/prev*100,'score':a.score,'signal':a.signal,'conf':a.confidence,'rsi':a.rsiV,'closes':c.length>30?c.sublist(c.length-30).map((e)=>e.close).toList():c.map((e)=>e.close).toList(),'spread':approxSpread(s,c.last.close)}); }catch(_){} }
 out.sort((x,y)=>(y['score'] as int).abs().compareTo((x['score'] as int).abs())); return out; }
double approxSpread(SymbolDef s,double price)=>s.label.contains('XAU')?0.35:s.kind=='binance'?price*0.0002:s.decimals==3?0.018:0.00012;
Color sigCol(int score)=>score>=25?const Color(0xFF16C784):score<=-25?const Color(0xFFEA3943):const Color(0xFFF0B429);
String sessionNow(){ final h=DateTime.now().hour; if(h>=13&&h<18)return 'London Session'; if(h>=18||h<3)return 'New York Session'; if(h>=5&&h<13)return 'Asia Session'; return 'Market Quiet'; }


class DashboardPage extends StatefulWidget{ const DashboardPage({super.key,required this.onPair}); final void Function(SymbolDef) onPair; @override State<DashboardPage> createState()=>_DashState(); }
class _DashState extends State<DashboardPage>{ List<Map<String,dynamic>> rows=[]; bool loading=true; String? err;
 double demoBalance=10000, demoInvested=0, todayPnl=0; int openCount=0;
 @override void initState(){super.initState();_load();}
 Future<void> _load() async { setState(()=>loading=true);
  final p=await SharedPreferences.getInstance(); demoBalance=p.getDouble('paper_balance')??10000;
  demoInvested=0; todayPnl=0; openCount=0;
  final raw=p.getString('paper_positions');
  if(raw!=null){ final now=DateTime.now(); final start=DateTime(now.year,now.month,now.day).millisecondsSinceEpoch;
   for(final e in (jsonDecode(raw) as List)){ final j=e as Map<String,dynamic>; final qty=(j['qty'] as num).toDouble(); final entry=(j['entry'] as num).toDouble();
    if(j['closed']==true){ if((j['time'] as int)>=start && j['exit']!=null){ final ex=(j['exit'] as num).toDouble(); todayPnl+=(j['side']=='BUY'?ex-entry:entry-ex)*qty; } }
    else { demoInvested+=qty*entry; openCount++; } } }
  final r=await scanPairs('1h'); if(mounted)setState((){rows=r;loading=false;err=r.isEmpty?'Data load failed. Internet check koro.':null;}); }
 void _demoInfo(String what)=>showDialog(context:context,builder:(_)=>AlertDialog(title:Text(what),content:const Text('Eta demo account. Real deposit/withdraw nai — signal app, trade nijer broker account-e.'),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('OK'))]));
 @override Widget build(BuildContext context){
  final bull=rows.where((r)=>(r['score'] as int)>=25).length;
  final bear=rows.where((r)=>(r['score'] as int)<=-25).length;
  final neutral=rows.length-bull-bear;
  final equity=demoBalance+demoInvested;
  return Scaffold(appBar:AppBar(title:const Row(children:[Icon(Icons.candlestick_chart,color:D.accent),SizedBox(width:8),Text('ForexPro',style:TextStyle(fontWeight:FontWeight.w900,fontSize:20))]),
   actions:[IconButton(onPressed:()=>ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Strong signal hole Analysis tab-e alert ashbe'))),icon:const Icon(Icons.notifications_none)),
    const Padding(padding:EdgeInsets.only(right:14),child:CircleAvatar(radius:16,backgroundColor:D.elevated,child:Icon(Icons.person,size:18,color:D.accent)))]),
  body:RefreshIndicator(onRefresh:_load,child:ListView(padding:const EdgeInsets.fromLTRB(16,8,16,20),children:[
   Row(children:[Container(width:8,height:8,decoration:BoxDecoration(color:sessionNow().contains('Quiet')?D.wait:D.buy,shape:BoxShape.circle)),const SizedBox(width:8),
    Text('${sessionNow()} • Market ${sessionNow().contains('Quiet')?'Quiet':'Open'}',style:const TextStyle(color:D.sub,fontSize:12))]),
   const SizedBox(height:12),
   Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:D.card,borderRadius:BorderRadius.circular(12),border:Border.all(color:D.border)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     const Text('Demo Balance',style:TextStyle(color:D.sub,fontSize:12)),
     Text('\$${demoBalance.toStringAsFixed(2)}',style:const TextStyle(fontSize:30,fontWeight:FontWeight.w900,fontFeatures:[FontFeature.tabularFigures()])),
     const SizedBox(height:10),
     Row(children:[_Stat('Equity','\$${equity.toStringAsFixed(2)}'),_Stat('In trades','\$${demoInvested.toStringAsFixed(2)}'),_Stat('Open','$openCount'),
      _Stat('Today','${todayPnl>=0?'+':''}\$${todayPnl.toStringAsFixed(2)}',color:todayPnl>=0?D.buy:D.sell)]),
     const SizedBox(height:14),
     Row(children:[Expanded(child:FilledButton(onPressed:()=>_demoInfo('Deposit'),child:const Text('Deposit'))),const SizedBox(width:10),
      Expanded(child:OutlinedButton(onPressed:()=>_demoInfo('Withdraw'),style:OutlinedButton.styleFrom(minimumSize:const Size(0,50),side:const BorderSide(color:D.border),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10))),child:const Text('Withdraw'))),
      const SizedBox(width:10),
      Expanded(child:OutlinedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const PortfolioPage())),style:OutlinedButton.styleFrom(minimumSize:const Size(0,50),side:const BorderSide(color:D.border),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10))),child:const Text('Portfolio')))]),
    ])),
   const SizedBox(height:16),
   if(rows.isNotEmpty)...[
    const Text('Market Sentiment (H1 scan)',style:TextStyle(fontSize:16,fontWeight:FontWeight.w800)),const SizedBox(height:8),
    ClipRRect(borderRadius:BorderRadius.circular(6),child:Row(children:[
     Expanded(flex:bull==0?1:bull*10,child:Container(height:10,color:D.buy)),
     Expanded(flex:neutral==0?1:neutral*10,child:Container(height:10,color:D.wait)),
     Expanded(flex:bear==0?1:bear*10,child:Container(height:10,color:D.sell))])),
    const SizedBox(height:6),
    Text('Bullish $bull • Neutral $neutral • Bearish $bear',style:const TextStyle(color:D.sub,fontSize:12)),
    const SizedBox(height:16),
    const Text('Watchlist',style:TextStyle(fontSize:16,fontWeight:FontWeight.w800)),const SizedBox(height:8),
    Container(decoration:BoxDecoration(color:D.card,borderRadius:BorderRadius.circular(12),border:Border.all(color:D.border)),
     child:Column(children:[for(var i=0;i<min(4,rows.length);i++)...[
      if(i>0)const Divider(height:1,color:D.border),
      ListTile(dense:true,title:Text(rows[i]['label'],style:const TextStyle(fontWeight:FontWeight.w800)),
       subtitle:Text(rows[i]['signal'],style:TextStyle(color:sigCol(rows[i]['score']),fontSize:12)),
       trailing:Row(mainAxisSize:MainAxisSize.min,children:[_Spark((rows[i]['closes'] as List).cast<double>(),(rows[i]['change'] as double)>=0?D.buy:D.sell),const SizedBox(width:10),
        Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[
         Text((rows[i]['price'] as double).toStringAsFixed((rows[i]['def'] as SymbolDef).decimals),style:const TextStyle(fontWeight:FontWeight.w900)),
         Text('${(rows[i]['change'] as double)>=0?'+':''}${(rows[i]['change'] as double).toStringAsFixed(2)}%',style:TextStyle(color:(rows[i]['change'] as double)>=0?D.buy:D.sell,fontSize:12))])]),
       onTap:()=>widget.onPair(rows[i]['def']))]])),
    const SizedBox(height:16)],
   const Text('Top Signals (H1)',style:TextStyle(fontSize:16,fontWeight:FontWeight.w800)),const SizedBox(height:8),
   if(loading)const Padding(padding:EdgeInsets.all(32),child:Center(child:CircularProgressIndicator()))
   else if(err!=null)Padding(padding:const EdgeInsets.all(16),child:Column(children:[Text(err!),const SizedBox(height:10),FilledButton(onPressed:_load,child:const Text('Retry'))]))
   else Container(decoration:BoxDecoration(color:D.card,borderRadius:BorderRadius.circular(12),border:Border.all(color:D.border)),
    child:Column(children:[for(var i=0;i<rows.length;i++)...[
     if(i>0)const Divider(height:1,color:D.border),
     ListTile(dense:true,leading:Text('#${i+1}',style:const TextStyle(fontWeight:FontWeight.w900,color:D.accent)),
      title:Text('${rows[i]['label']}  ${rows[i]['signal']}',style:TextStyle(fontWeight:FontWeight.w800,color:sigCol(rows[i]['score']))),
      subtitle:Text('RSI ${(rows[i]['rsi'] as double).toStringAsFixed(0)} • tap for Chart & Trade',style:const TextStyle(color:D.muted,fontSize:12)),
      trailing:Text('${rows[i]['conf']}%',style:const TextStyle(fontWeight:FontWeight.w900)),onTap:()=>widget.onPair(rows[i]['def']))]])),
   const SizedBox(height:14),
   const Text('Signal mane guarantee na. Demo-te test kore nijer broker-e trade koro. Data: Yahoo/Binance public fallback; TwelveData key backend-e bosle primary hobe.',style:TextStyle(color:D.wait,fontSize:12,height:1.4)),
  ])));}
}
class _Stat extends StatelessWidget{ const _Stat(this.label,this.value,{this.color}); final String label,value; final Color? color;
 @override Widget build(BuildContext context)=>Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
  Text(label,style:const TextStyle(color:D.muted,fontSize:11)),
  Text(value,style:TextStyle(fontWeight:FontWeight.w800,color:color??D.text,fontFeatures:const [FontFeature.tabularFigures()]))])); }


class MarketsPage extends StatefulWidget{ const MarketsPage({super.key,required this.onPair}); final void Function(SymbolDef) onPair; @override State<MarketsPage> createState()=>_MarketsState(); }
class _MarketsState extends State<MarketsPage>{ List<Map<String,dynamic>> rows=[]; bool loading=true; Set<String> favs={}; String query=''; String cat='All';
 @override void initState(){super.initState();_load();}
 Future<void> _load() async { setState(()=>loading=true); final p=await SharedPreferences.getInstance(); favs=(p.getStringList('favorites')??[]).toSet(); final r=await scanPairs('1h'); if(mounted)setState((){rows=r;loading=false;}); }
 Future<void> _toggleFav(String label) async { setState(()=>favs.contains(label)?favs.remove(label):favs.add(label)); final p=await SharedPreferences.getInstance(); await p.setStringList('favorites',favs.toList()); }
 bool _inCat(Map<String,dynamic> r){ final l=r['label'] as String;
  return cat=='All'||(cat=='Favorites'&&favs.contains(l))||(cat=='Metals'&&l.contains('XAU'))||
   (cat=='Crypto'&&(l.contains('BTC')||l.contains('ETH')))||
   (cat=='Forex'&&!l.contains('XAU')&&!l.contains('BTC')&&!l.contains('ETH')); }
 @override Widget build(BuildContext context){
  final shown=rows.where((r)=>_inCat(r)&&(query.isEmpty||(r['label'] as String).toLowerCase().contains(query.toLowerCase()))).toList();
  return Scaffold(appBar:AppBar(title:const Text('Markets',style:TextStyle(fontWeight:FontWeight.w900,fontSize:20)),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh))]),
  body:Column(children:[
   Padding(padding:const EdgeInsets.fromLTRB(16,4,16,10),child:TextField(onChanged:(v)=>setState(()=>query=v),
    decoration:const InputDecoration(hintText:'Search pair…',prefixIcon:Icon(Icons.search,color:D.muted),isDense:true))),
   SizedBox(height:40,child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),children:[
    for(final c in ['All','Forex','Metals','Crypto','Favorites'])
     Padding(padding:const EdgeInsets.only(right:8),child:ChoiceChip(label:Text(c),selected:cat==c,
      selectedColor:D.accent,backgroundColor:D.card,side:const BorderSide(color:D.border),
      labelStyle:TextStyle(color:cat==c?Colors.white:D.sub,fontWeight:FontWeight.w700),
      onSelected:(_)=>setState(()=>cat=c)))])),
   const Padding(padding:EdgeInsets.fromLTRB(16,8,16,0),child:Align(alignment:Alignment.centerLeft,
    child:Text('Bid / Ask / Spread approx (public data, broker-e alada hote pare)',style:TextStyle(color:D.muted,fontSize:11)))),
   Expanded(child:loading?const Center(child:CircularProgressIndicator())
    :shown.isEmpty?const Center(child:Text('No pair found',style:TextStyle(color:D.sub)))
    :ListView(padding:const EdgeInsets.all(12),children:[
     Container(decoration:BoxDecoration(color:D.card,borderRadius:BorderRadius.circular(12),border:Border.all(color:D.border)),
      child:Column(children:[for(var i=0;i<shown.length;i++)...[
       if(i>0)const Divider(height:1,color:D.border),
       Builder(builder:(_){ final r=shown[i]; final dec=(r['def'] as SymbolDef).decimals; final price=r['price'] as double; final spread=r['spread'] as double;
        return ListTile(
         leading:IconButton(icon:Icon(favs.contains(r['label'])?Icons.star:Icons.star_border,color:D.wait),onPressed:()=>_toggleFav(r['label'])),
         title:Text(r['label'],style:const TextStyle(fontWeight:FontWeight.w800)),
         subtitle:Text('Bid ${(price-spread/2).toStringAsFixed(dec)} - Ask ${(price+spread/2).toStringAsFixed(dec)}\nSpread ~${spread.toStringAsFixed(dec)} • ${r['signal']} ${r['conf']}%',
          style:TextStyle(color:sigCol(r['score']),fontSize:11,height:1.35)),
         isThreeLine:true,
         trailing:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[
          _Spark((r['closes'] as List).cast<double>(),(r['change'] as double)>=0?D.buy:D.sell),
          Text('${(r['change'] as double)>=0?'+':''}${(r['change'] as double).toStringAsFixed(2)}%',style:TextStyle(color:(r['change'] as double)>=0?D.buy:D.sell,fontSize:12,fontWeight:FontWeight.w800))]),
         onTap:()=>widget.onPair(r['def'])); })]])),
    ])),
  ])); } }


class NewsPage extends StatefulWidget{ const NewsPage({super.key}); @override State<NewsPage> createState()=>_NewsState(); }
class _NewsState extends State<NewsPage>{ List<Map<String,dynamic>> rows=[]; bool loading=true;
 @override void initState(){super.initState();scanPairs('1h').then((r){if(mounted)setState((){rows=r;loading=false;});});}
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('News',style:TextStyle(fontWeight:FontWeight.w900,fontSize:20))),
  body:ListView(padding:const EdgeInsets.all(16),children:[
   const Text('Market Pulse',style:TextStyle(fontSize:16,fontWeight:FontWeight.w800)),
   const Text('Live H1 scan theke — eta news na, market obostha',style:TextStyle(color:D.muted,fontSize:12)),
   const SizedBox(height:10),
   if(loading)const Padding(padding:EdgeInsets.all(28),child:Center(child:CircularProgressIndicator()))
   else if(rows.isEmpty)const Text('Data load hoyni. Internet check koro.',style:TextStyle(color:D.sub))
   else for(final r in rows.take(5)) Padding(padding:const EdgeInsets.only(bottom:10),
    child:Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:D.card,borderRadius:BorderRadius.circular(12),border:Border.all(color:D.border)),
     child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
       Text('${r['label']} ${r['signal']}',style:TextStyle(fontWeight:FontWeight.w900,color:sigCol(r['score']))),
       Text('Confidence ${r['conf']}% • RSI ${(r['rsi'] as double).toStringAsFixed(0)} • ${(r['change'] as double)>=0?'+':''}${(r['change'] as double).toStringAsFixed(2)}%',style:const TextStyle(color:D.sub,fontSize:12))])),
      Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),decoration:BoxDecoration(color:sigCol(r['score']).withValues(alpha:.15),borderRadius:BorderRadius.circular(20)),
       child:Text((r['score'] as int)>=25?'Bullish':(r['score'] as int)<=-25?'Bearish':'Neutral',style:TextStyle(color:sigCol(r['score']),fontSize:11,fontWeight:FontWeight.w800)))]))),
   const SizedBox(height:8),
   Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:D.card,borderRadius:BorderRadius.circular(12),border:Border.all(color:D.border)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text(sessionNow(),style:const TextStyle(fontSize:17,fontWeight:FontWeight.w900)),const SizedBox(height:8),
     const Text('Asia 5am-2pm BD\nLondon 1pm-10pm BD\nNew York 6pm-3am BD\nLondon+NY overlap = best liquidity',style:TextStyle(height:1.5,color:D.sub))])),
   const SizedBox(height:12),
   Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:D.elevated,borderRadius:BorderRadius.circular(12),border:Border.all(color:D.border)),
    child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Text('Economic Calendar',style:TextStyle(fontSize:16,fontWeight:FontWeight.w900,color:D.wait)),SizedBox(height:8),
     Text('Calendar API ekhono connected na (TradingEconomics/TwelveData key pending). Fake news/event dekhano hobe na. Key backend-e bosle high-impact news, actual/forecast/previous ekhane ashbe.',style:TextStyle(height:1.45,color:D.sub))])),
   const SizedBox(height:12),
   const Text('High-impact news-er somoy (NFP, CPI, FOMC) spread bare, signal fail hote pare — news-er age-pore sabdhane trade koro.',style:TextStyle(color:D.muted,height:1.4,fontSize:12)),
  ])); }

class ProfilePage extends StatefulWidget{ const ProfilePage({super.key}); @override State<ProfilePage> createState()=>_ProfileState(); }
class _ProfileState extends State<ProfilePage>{ bool alerts=true; int histCount=0; String acc='—'; VoicePrefs vp=VoicePrefs(); bool hasGemini=false; final keyCtrl=TextEditingController(); bool? bnAvail;
 @override void initState(){super.initState();_load();}
 Future<void> _load() async { final p=await SharedPreferences.getInstance(); alerts=p.getBool('alerts_on')??true;
  final raw=p.getString('signal_history'); if(raw!=null){ final h=(jsonDecode(raw) as List).cast<Map<String,dynamic>>(); histCount=h.length; final done=h.where((e)=>e['result']!='pending').toList(); if(done.isNotEmpty)acc='${(done.where((e)=>e['result']=='WIN').length/done.length*100).toStringAsFixed(0)}% (${done.length} closed)'; }
  vp=await VoicePrefs.load(); hasGemini=((await VoiceService.geminiKey())??'').isNotEmpty; bnAvail=await VoiceService.banglaAvailable();
  if(mounted)setState((){}); }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(backgroundColor:const Color(0xFF080D17),title:const Text('Profile',style:TextStyle(fontWeight:FontWeight.w900,fontSize:20))),
  body:ListView(padding:const EdgeInsets.all(16),children:[
   const CircleAvatar(radius:36,backgroundColor:Color(0xFF131E2D),child:Icon(Icons.person,size:36,color:Color(0xFF4C8DFF))),
   const SizedBox(height:10),const Center(child:Text('Memory Signal User',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900))),
   const Center(child:Text('Login/Firebase ekhono setup na — app local mode-e chole',style:TextStyle(color:Colors.white54,fontSize:12))),
   const SizedBox(height:18),
   Card(color:const Color(0xFF131E2D),child:Column(children:[
    SwitchListTile(title:const Text('Strong Signal Alerts'),subtitle:const Text('Confidence 70%+ in-app alert + vibration'),value:alerts,onChanged:(v)async{setState(()=>alerts=v);final p=await SharedPreferences.getInstance();await p.setBool('alerts_on',v);}),
    ListTile(leading:const Icon(Icons.history),title:const Text('Signal History'),subtitle:Text('$histCount signals • Accuracy $acc')),
    const ListTile(leading:Icon(Icons.cloud_outlined),title:Text('Data Source'),subtitle:Text('Fallback: Yahoo/Binance public • TwelveData: key pending (backend)')),
    const ListTile(leading:Icon(Icons.info_outline),title:Text('Version'),subtitle:Text('Memory Signal v6.0.0 - ForexPro Design + Voice')),
    const Divider(),
    const ListTile(leading:Icon(Icons.volume_up,color:Color(0xFF4C8DFF)),title:Text('Voice Analysis',style:TextStyle(fontWeight:FontWeight.w900)),subtitle:Text('App analysis voice-e bole dibe')),
    SwitchListTile(title:const Text('Voice ON'),value:vp.enabled,onChanged:(v){setState(()=>vp.enabled=v);vp.save();}),
    SwitchListTile(title:const Text('Strong signal-e auto voice'),subtitle:const Text('Confidence 70%+ hole nije theke bolbe'),value:vp.autoSpeakStrong,onChanged:(v){setState(()=>vp.autoSpeakStrong=v);vp.save();}),
    ListTile(title:const Text('Voice Language'),trailing:SegmentedButton<String>(segments:const [ButtonSegment(value:'bn',label:Text('বাংলা')),ButtonSegment(value:'en',label:Text('English'))],selected:{vp.lang},onSelectionChanged:(v){setState(()=>vp.lang=v.first);vp.save();})),
    if(bnAvail==false) const ListTile(leading:Icon(Icons.warning_amber,color:Color(0xFFF0B429)),title:Text('Bangla voice phone-e nai'),subtitle:Text('Settings > Text-to-speech theke Bangla voice download koro, nahole English-e bolbe')),
    ListTile(leading:const Icon(Icons.play_circle_outline),title:const Text('Test Voice'),onTap:()=>VoiceService.speak(vp.lang=='bn'?'Memory Signal voice analysis ready. Signal strong hole ami bole dibo.':'Memory Signal voice analysis is ready.',vp.lang)),
    const Divider(),
    ListTile(leading:const Icon(Icons.auto_awesome,color:Color(0xFF4C8DFF)),title:const Text('Gemini AI Voice',style:TextStyle(fontWeight:FontWeight.w900)),subtitle:Text(hasGemini?'Key saved (secure) - AI summary cholbe':'Nijer Gemini API key bosao (aistudio.google.com theke free)')),
    Padding(padding:const EdgeInsets.fromLTRB(16,4,16,8),child:TextField(controller:keyCtrl,obscureText:true,decoration:const InputDecoration(labelText:'Gemini API Key',border:OutlineInputBorder(),helperText:'Key phone-e encrypted thakbe, share hobe na'))),
    Padding(padding:const EdgeInsets.fromLTRB(16,0,16,14),child:Row(children:[
      Expanded(child:FilledButton(onPressed:()async{ if(keyCtrl.text.trim().isEmpty)return; await VoiceService.saveGeminiKey(keyCtrl.text); keyCtrl.clear(); if(mounted){setState(()=>hasGemini=true); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gemini key saved')));} },child:const Text('Save Key'))),
      const SizedBox(width:10),
      Expanded(child:OutlinedButton(onPressed:hasGemini?()async{ await VoiceService.deleteGeminiKey(); if(mounted)setState(()=>hasGemini=false); }:null,child:const Text('Delete Key'))),
    ])),
   ])),
   const SizedBox(height:14),
   Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:const Color(0xFF192638),borderRadius:BorderRadius.circular(12)),
    child:const Text('⚠️ Eta analysis app, financial advice na. Profit guarantee nai. Real trade nijer broker account-e, nijer risk-e.',style:TextStyle(color:Color(0xFFF0B429),height:1.4))),
  ])); }


class PortfolioPage extends StatefulWidget{ const PortfolioPage({super.key}); @override State<PortfolioPage> createState()=>_PortfolioState(); }
class _PortfolioState extends State<PortfolioPage>{ double balance=10000; List<Map<String,dynamic>> pos=[]; Map<String,double> live={}; bool loading=true;
 @override void initState(){super.initState();_load();}
 Future<void> _load() async { final p=await SharedPreferences.getInstance(); balance=p.getDouble('paper_balance')??10000;
  final raw=p.getString('paper_positions'); pos=raw==null?[]:(jsonDecode(raw) as List).cast<Map<String,dynamic>>();
  for(final j in pos.where((e)=>e['closed']!=true)){ final def=symbols.where((x)=>x.label==j['symbol']);
   if(def.isNotEmpty){ try{ final c=await fetchCandles(def.first,'1h'); live[j['symbol']]=c.last.close; }catch(_){} } }
  if(mounted)setState(()=>loading=false); }
 double _pnl(Map<String,dynamic> j){ final qty=(j['qty'] as num).toDouble(); final entry=(j['entry'] as num).toDouble();
  final px=j['closed']==true?(j['exit'] as num?)?.toDouble()??entry:live[j['symbol']]??entry;
  return (j['side']=='BUY'?px-entry:entry-px)*qty; }
 Future<void> _save() async { final p=await SharedPreferences.getInstance();
  await p.setDouble('paper_balance',balance); await p.setString('paper_positions',jsonEncode(pos)); }
 Future<void> _close(Map<String,dynamic> j) async { final px=live[j['symbol']]; if(px==null)return;
  balance+=(j['qty'] as num).toDouble()*(j['entry'] as num).toDouble()+_pnl(j);
  j['exit']=px; j['closed']=true; await _save(); if(mounted)setState((){}); }
 @override Widget build(BuildContext context){ final open=pos.where((e)=>e['closed']!=true).toList();
  final closed=pos.where((e)=>e['closed']==true).toList();
  final invested=open.fold(0.0,(sum,j)=>sum+(j['qty'] as num).toDouble()*(j['entry'] as num).toDouble());
  final openPnl=open.fold(0.0,(sum,j)=>sum+_pnl(j));
  return Scaffold(appBar:AppBar(title:const Text('Portfolio / Orders',style:TextStyle(fontWeight:FontWeight.w900)),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh))]),
  body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
   Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:D.card,borderRadius:BorderRadius.circular(12),border:Border.all(color:D.border)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     const Text('Demo Equity',style:TextStyle(color:D.sub,fontSize:12)),
     Text('\$${(balance+invested+openPnl).toStringAsFixed(2)}',style:const TextStyle(fontSize:28,fontWeight:FontWeight.w900)),
     const SizedBox(height:10),
     Row(children:[_Stat('Balance','\$${balance.toStringAsFixed(2)}'),_Stat('In trades','\$${invested.toStringAsFixed(2)}'),
      _Stat('Open P/L','${openPnl>=0?'+':''}\$${openPnl.toStringAsFixed(2)}',color:openPnl>=0?D.buy:D.sell)])])),
   const SizedBox(height:16),const Text('Open Positions',style:TextStyle(fontSize:16,fontWeight:FontWeight.w800)),const SizedBox(height:8),
   if(open.isEmpty)const Text('Open demo position nai. Chart & Trade theke DEMO BUY/SELL koro.',style:TextStyle(color:D.sub))
   else for(final j in open) Card(child:ListTile(
    title:Text('${j['symbol']} ${j['side']}',style:TextStyle(fontWeight:FontWeight.w900,color:j['side']=='BUY'?D.buy:D.sell)),
    subtitle:Text('Entry ${j['entry']} • Live ${live[j['symbol']]?.toString()??'—'}',style:const TextStyle(color:D.sub,fontSize:12)),
    trailing:Row(mainAxisSize:MainAxisSize.min,children:[
     Text('${_pnl(j)>=0?'+':''}\$${_pnl(j).toStringAsFixed(2)}',style:TextStyle(fontWeight:FontWeight.w900,color:_pnl(j)>=0?D.buy:D.sell)),
     TextButton(onPressed:live[j['symbol']]==null?null:()=>_close(j),child:const Text('Close'))]))),
   const SizedBox(height:16),const Text('Pending Orders',style:TextStyle(fontSize:16,fontWeight:FontWeight.w800)),const SizedBox(height:8),
   const Text('Pending order system ekhono nai — demo market order only.',style:TextStyle(color:D.sub)),
   const SizedBox(height:16),const Text('History',style:TextStyle(fontSize:16,fontWeight:FontWeight.w800)),const SizedBox(height:8),
   if(closed.isEmpty)const Text('Closed trade nai.',style:TextStyle(color:D.sub))
   else for(final j in closed.take(20)) Card(child:ListTile(dense:true,
    title:Text('${j['symbol']} ${j['side']} @ ${j['entry']}',style:const TextStyle(fontWeight:FontWeight.w700)),
    trailing:Text('${_pnl(j)>=0?'+':''}\$${_pnl(j).toStringAsFixed(2)}',style:TextStyle(fontWeight:FontWeight.w900,color:_pnl(j)>=0?D.buy:D.sell)))),
   const SizedBox(height:16),
   OutlinedButton(onPressed:()async{ balance=10000; pos.clear(); await _save(); if(mounted)setState((){}); },
    style:OutlinedButton.styleFrom(side:const BorderSide(color:D.border),minimumSize:const Size(0,50)),child:const Text('Reset Demo \$10000')),
  ])); } }
