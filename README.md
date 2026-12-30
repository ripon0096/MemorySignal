# Memory Signal (ForexPro)

Premium dark Forex market analysis and trading-signal Flutter app (Android-first).

## Features
- Live pairs: EUR/USD, GBP/USD, USD/JPY, AUD/USD, USD/CAD, GBP/JPY, XAU/USD, BTC, ETH
- Timeframes M1–W1, candlestick chart + EMA, RSI/MACD panels
- Technical analysis: EMA 20/50/200, SMA, Bollinger Bands, ATR, ADX, support/resistance, candlestick patterns, SMC heuristics (BOS/CHoCH, order blocks, FVG)
- BUY / SELL / WAIT signals with Entry, SL, TP1–TP3, risk/reward and confidence (not a win guarantee)
- Multi-timeframe confirmation, all-pairs scan ranking, signal history/accuracy
- Demo paper trading ($10,000 virtual), risk calculator, favorites, sessions, alerts
- Bangla/English voice analysis (live call-style updates) + optional Gemini AI voice summary using the user's own key stored encrypted on-device
- Signal-only public app: no broker order execution, no API key in the app; users trade in their own account

## Backend
`backend/` contains a FastAPI service (Twelve Data key only via server environment variable `TWELVEDATA_API_KEY`, see `backend/.env.example`). Endpoints: `/health`, `/candles`, `/signal`, `/scan`, `/calendar`, `/usage`, WebSocket `/ws/prices`. See `backend/README.md` and `backend/schema.sql`.

## Run
```bash
flutter pub get
flutter run
```

## Disclaimer
Market analysis only, not financial advice. Trading involves risk; no signal is 100% accurate.
