-- Memory Signal PostgreSQL schema
CREATE TABLE IF NOT EXISTS users(id UUID PRIMARY KEY DEFAULT gen_random_uuid(), email TEXT UNIQUE NOT NULL, display_name TEXT, created_at TIMESTAMPTZ DEFAULT now());
CREATE TABLE IF NOT EXISTS watchlists(user_id UUID REFERENCES users(id), symbol TEXT NOT NULL, PRIMARY KEY(user_id,symbol));
CREATE TABLE IF NOT EXISTS signals(id BIGSERIAL PRIMARY KEY, symbol TEXT NOT NULL, timeframe TEXT NOT NULL, direction TEXT CHECK(direction IN ('BUY','SELL','WAIT')), entry NUMERIC, stop_loss NUMERIC, tp1 NUMERIC, tp2 NUMERIC, tp3 NUMERIC, confidence INT, reasons JSONB, created_at TIMESTAMPTZ DEFAULT now(), result TEXT DEFAULT 'pending', exit_price NUMERIC, closed_at TIMESTAMPTZ);
CREATE TABLE IF NOT EXISTS price_alerts(id BIGSERIAL PRIMARY KEY, user_id UUID REFERENCES users(id), symbol TEXT NOT NULL, target_price NUMERIC NOT NULL, direction TEXT, active BOOLEAN DEFAULT true, created_at TIMESTAMPTZ DEFAULT now());
CREATE TABLE IF NOT EXISTS api_usage(id BIGSERIAL PRIMARY KEY, provider TEXT, endpoint TEXT, credits INT DEFAULT 1, created_at TIMESTAMPTZ DEFAULT now());
CREATE INDEX IF NOT EXISTS idx_signals_symbol_time ON signals(symbol,created_at DESC);
