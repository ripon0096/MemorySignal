# Memory Signal Backend (FastAPI)
## Run
pip install -r requirements.txt
cp .env.example .env  # fill keys on server only
uvicorn main:app --host 0.0.0.0 --port 8000
## Endpoints
- GET /health — key status, mode
- GET /candles?symbol=EUR/USD&interval=1h — TwelveData OHLC (503 if no key)
- GET /signal?symbol=EUR/USD&interval=1h
- GET /scan?interval=1h
- GET /calendar — 503 until TRADINGECONOMICS_API_KEY set (no fake events)
- GET /usage — request counter
- WS /ws/prices — live prices if TwelveData key set, else explicit error
## DB
schema.sql = PostgreSQL tables (users, watchlists, signals, price_alerts, api_usage)
## Keys
TwelveData free: twelvedata.com signup -> API key -> server env TWELVEDATA_API_KEY only.
Check plan credits + commercial redistribution licence before public launch.
