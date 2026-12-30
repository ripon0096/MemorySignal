"""Memory Signal backend - TwelveData primary, key ONLY in env TWELVEDATA_API_KEY.
No key = /health reports fallback mode; app uses free Yahoo/Binance public data.
Never put key in app. Deploy: uvicorn main:app --host 0.0.0.0 --port 8000
Endpoints: /health /candles?symbol=EUR/USD&interval=1h /signal?symbol=EUR/USD&interval=1h /scan
"""
import os, httpx
from fastapi import FastAPI, HTTPException
app=FastAPI(title="Memory Signal API")
KEY=os.getenv("TWELVEDATA_API_KEY","")
PAIRS=["EUR/USD","GBP/USD","USD/JPY","AUD/USD","USD/CAD","GBP/JPY","XAU/USD"]
@app.get("/health")
def health(): return {"ok":True,"twelvedata_key_set":bool(KEY),"mode":"twelvedata" if KEY else "fallback-no-key","pairs":PAIRS}
async def td(symbol,interval,outputsize=200):
    if not KEY: raise HTTPException(503,"TWELVEDATA_API_KEY not set on server")
    async with httpx.AsyncClient(timeout=20) as c:
        r=await c.get("https://api.twelvedata.com/time_series",params={"symbol":symbol,"interval":interval,"outputsize":outputsize,"apikey":KEY})
    j=r.json()
    if "values" not in j: raise HTTPException(502,str(j.get("message","TwelveData error")))
    return list(reversed(j["values"]))
@app.get("/candles")
async def candles(symbol:str="EUR/USD",interval:str="1h"): return {"symbol":symbol,"interval":interval,"candles":await td(symbol,interval)}
def ema(v,p):
    k=2/(p+1); out=[]; prev=v[0]
    for i,x in enumerate(v): prev=x if i==0 else x*k+prev*(1-k); out.append(prev)
    return out
@app.get("/signal")
async def signal(symbol:str="EUR/USD",interval:str="1h"):
    vals=await td(symbol,interval); closes=[float(v["close"]) for v in vals]
    e20,e50=ema(closes,20)[-1],ema(closes,50)[-1]; price=closes[-1]
    score=(30 if e20>e50 else -30)+(15 if price>e20 else -15)
    sig="BUY" if score>=25 else "SELL" if score<=-25 else "WAIT"
    return {"symbol":symbol,"interval":interval,"price":price,"signal":sig,"score":score,"note":"Analysis only, no auto trade, no guarantee"}
@app.get("/scan")
async def scan(interval:str="1h"):
    return {"results":[await signal(s,interval) for s in PAIRS]}

# ---- v4 additions: calendar (honest), websocket, usage ----
import asyncio, time
from fastapi import WebSocket
_usage={"requests":0,"started":time.time()}
@app.middleware("http")
async def count_usage(request, call_next):
    _usage["requests"]+=1
    return await call_next(request)
@app.get("/usage")
def usage(): return _usage
@app.get("/calendar")
def calendar():
    if not os.getenv("TRADINGECONOMICS_API_KEY"):
        raise HTTPException(503,"Economic calendar not configured: TRADINGECONOMICS_API_KEY missing on server. No fake events returned.")
    return {"events":[]}
@app.websocket("/ws/prices")
async def ws_prices(ws: WebSocket):
    await ws.accept()
    if not KEY:
        await ws.send_json({"error":"TWELVEDATA_API_KEY not set on server; live stream unavailable, no fake prices"})
        await ws.close(); return
    try:
        while True:
            async with httpx.AsyncClient(timeout=20) as c:
                r=await c.get("https://api.twelvedata.com/price",params={"symbol":",".join(PAIRS),"apikey":KEY})
            await ws.send_json(r.json())
            await asyncio.sleep(15)
    except Exception:
        return
