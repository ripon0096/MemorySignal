# Memory Signal v6 — ForexPro Figma Design Applied

Date: 2026-12-30
Version: 6.0.0+6, package `com.memory.signal_bot`, debug-signed.

## Design applied (Figma ForexPro brief)
- Tokens: bg `#080D17`, bg2 `#0E1624`, card `#131E2D`, elevated `#192638`,
  text `#F4F7FB`, sub `#9AA9BA`, muted `#718096`, border `#263447`,
  BUY `#16C784`, SELL `#EA3943`, WAIT `#F0B429`, accent `#4C8DFF`.
- 12px card radius, 10px buttons, 8px inputs, tabular figures, Inter/Roboto fallback.
- Home: ForexPro header, session/market status, Demo Balance card
  (balance/equity/in-trades/open/today P/L from real demo prefs),
  Deposit/Withdraw (honest demo-only dialog), Portfolio shortcut,
  market sentiment bar (live H1 scan), watchlist with sparklines, Top Signals.
- Markets: search, All/Forex/Metals/Crypto/Favorites chips,
  bid/ask/spread approx (labelled approx, public data), sparkline, % change, star.
- Chart & Trade (Analysis tab): pair/timeframe selectors, candlestick + EMA20,
  RSI/MACD panels, signal card with arc gauge (Strong Buy…Strong Sell),
  Entry/SL/TP1-3/R:R, lot size 0.01–1.0, big red SELL / green BUY demo buttons
  with confirmation (demo only, writes same paper-trading prefs).
- News: Market Pulse from live scan with Bullish/Bearish/Neutral tags
  (labelled not-news), sessions, honest Economic Calendar placeholder.
- Portfolio / Orders: demo equity, balance/in-trades/open P/L (live prices),
  open positions with Close, pending orders honest empty state, history, reset.
- Profile: account card, Portfolio tile, history/accuracy, data source,
  voice + Gemini settings unchanged, v6 version, risk disclaimer.

## Kept from v5
Signal engine (EMA/MACD/RSI/Bollinger/ATR/ADX/SMC heuristics), multi-timeframe,
all-pairs scan, history/accuracy, alerts, risk calculator, demo paper trading,
Bangla/English voice analysis, live call-style voice, Gemini AI voice
(user key, Keystore), favorites, sessions. No auto-trade, no API key in app.

## Skills read/applied
- frontend-design-pro (full): semantic tokens, tabular numbers, one primary
  action, complete states, no filler copy.
- flutter-ui-design (full): reference-parity redesign, token-first, realistic data.
- mobile-app-ux-auditor (full): preserve working flows, honest empty states.

## Verification
- `flutter analyze`: 11 info lints only, no errors.
- `flutter test`: 8/8 passed (3 analysis + 3 voice + 2 new design-token/spread).
- Release APK build: see delivery note (apksigner/aapt checked after build).
- Screenshots: PIL demo renders in `~/workspace/your_files/signal-v6-screenshots/`
  (labelled DEMO RENDER, example data — not phone captures), visually checked.

## Honest limits
- Not phone-tested. Bid/ask/spread are approximations from public mid-price data.
- Deposit/Withdraw are demo-only dialogs; no real money movement.
- News/calendar API still not connected; no fake events shown.
- TwelveData backend key still pending; Yahoo/Binance fallback data.
- Debug-signed; production keystore needed before Play Store.
