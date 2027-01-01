module main

fn test_parse_crypto_forms() {
	btc := parse_symbol_for('crypto', 'BTC') or { panic(err) }
	assert btc.market == 'crypto' && btc.native == 'BTCIDR' && btc.display() == 'BTC/IDR'
	usdt := parse_symbol_for('crypto', 'btc/usdt') or { panic(err) }
	assert usdt.native == 'BTCUSDT' && usdt.quote == 'USDT'
	// bare USD is an unsupported explicit crypto quote
	mut failed := false
	_ := parse_symbol_for('crypto', 'USD') or {
		failed = true
		Symbol{}
	}
	assert failed
}

fn test_parse_idx_and_us_forms() {
	idx := parse_symbol_for('crypto', 'BBCA.JK') or { panic(err) }
	assert idx.market == 'idx' && idx.native == 'BBCA.JK' && idx.quote == 'IDR'
	idx2 := parse_symbol_for('idx', 'TLKM') or { panic(err) }
	assert idx2.native == 'TLKM.JK'
	us := parse_symbol_for('us', 'AAPL') or { panic(err) }
	assert us.market == 'us' && us.native == 'AAPL' && us.quote == 'USD'
	dollar := parse_symbol_for('crypto', '$NVDA') or { panic(err) }
	assert dollar.market == 'us' && dollar.native == 'NVDA'
	index := parse_symbol_for('crypto', '^GSPC') or { panic(err) }
	assert index.market == 'us' && index.native == '^GSPC'
	brkb := parse_symbol_for('us', 'BRK.B') or { panic(err) }
	assert brkb.native == 'BRK-B'
}

fn test_profile_defaults() {
	c := profile_for('crypto')
	assert c.ema_fast == 20 && c.ema_slow == 50 && c.cache_ttl_min == 5
	assert c.sma_periods == [20, 50, 200]
	s := profile_for('idx')
	assert s.cache_ttl_min == 60 && s.sr_tol_pct == 1.0
}

fn test_yahoo_adjclose_scaling() {
	body := '{"chart":{"result":[{"meta":{"symbol":"BBCA.JK","longName":"Bank Central Asia Tbk","gmtoffset":25200},"timestamp":[1735689600],"indicators":{"quote":[{"open":[100.0],"high":[110.0],"low":[90.0],"close":[105.0],"volume":[1000.0]}],"adjclose":[{"adjclose":[52.5]}]}}],"error":null}}'
	candles := yahoo_to_candles(body, 'BBCA.JK') or { panic(err) }
	assert candles.len == 1
	c := candles[0]
	// factor 52.5/105 = 0.5 applied to every OHLC field
	assert c.close == 52.5 && c.open == 50.0 && c.high == 55.0 && c.low == 45.0
	assert c.volume == 1000.0
	assert c.date == '2025-01-01'
}

fn test_yahoo_no_data_error() {
	body := '{"chart":{"result":null,"error":{"code":"Not Found","description":"No data found, symbol may be delisted"}}}'
	mut failed := false
	_ := yahoo_to_candles(body, 'XXXX') or {
		failed = err.msg().contains('no data')
		[]Candle{}
	}
	assert failed
}
