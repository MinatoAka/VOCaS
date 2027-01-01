module main

// Candle is one daily OHLCV bar. The field layout mirrors Go's
// chronos-calc Candle so fixtures can be shared with the oracle.
pub struct Candle {
pub mut:
	date   string
	pair   string
	open   f64
	high   f64
	low    f64
	close  f64
	volume f64
}

fn all_finite(values []f64) bool {
	for v in values {
		if v != v || v > 1e308 || v < -1e308 {
			return false
		}
	}
	return true
}

// sma_last returns the mean of the last `period` values, mirroring
// chronos-calc SMA: none when period <= 0, fewer values than the
// period, or any non-finite input value.
pub fn sma_last(values []f64, period int) ?f64 {
	if period <= 0 || values.len < period || !all_finite(values) {
		return none
	}
	mut sum := 0.0
	for v in values[values.len - period..] {
		sum += v
	}
	return sum / f64(period)
}

// ema_series returns the full EMA series with the chronos-calc seed
// rule: the first `period` entries are the SMA of the first period
// values, then the recurrence v*k + prev*(1-k) with k = 2/(period+1)
// applies. Empty when the input is shorter than the period or holds
// non-finite values.
pub fn ema_series(values []f64, period int) []f64 {
	if period <= 0 || values.len < period || !all_finite(values) {
		return []f64{}
	}
	mut sum := 0.0
	for i in 0 .. period {
		sum += values[i]
	}
	seed := sum / f64(period)
	k := 2.0 / f64(period + 1)
	mut out := []f64{len: values.len}
	for i in 0 .. period {
		out[i] = seed
	}
	for i in period .. values.len {
		out[i] = values[i] * k + out[i - 1] * (1 - k)
	}
	return out
}

// ema_last_two returns the last EMA value and the one before it
// (the seed value when the series is still in its seed region).
pub fn ema_last_two(values []f64, period int) (f64, f64) {
	s := ema_series(values, period)
	if s.len == 0 {
		return 0.0, 0.0
	}
	if s.len == 1 {
		return s[0], s[0]
	}
	return s[s.len - 2], s[s.len - 1]
}

// ema_trend compares the last short and long EMAs: 'Bullish',
// 'Bearish', or 'Neutral' ('' when there is not enough data).
pub fn ema_trend(closes []f64, short int, long int) string {
	if closes.len < long || short <= 0 || short >= long {
		return ''
	}
	_, short_last := ema_last_two(closes, short)
	_, long_last := ema_last_two(closes, long)
	if short_last > long_last {
		return 'Bullish'
	}
	if short_last < long_last {
		return 'Bearish'
	}
	return 'Neutral'
}

// ema_cross_latest mirrors chronos-calc EMACrossWith on the latest
// bar: 'bullish' when the previous close was strictly below the
// previous EMA and the last close is strictly above the last EMA,
// 'bearish' for the mirror case, '' otherwise (or not enough data).
pub fn ema_cross_latest(closes []f64, period int) string {
	if period <= 0 || closes.len < period + 1 {
		return ''
	}
	prev_ema, ema := ema_last_two(closes, period)
	prev_close := closes[closes.len - 2]
	last_close := closes[closes.len - 1]
	if prev_close < prev_ema && last_close > ema {
		return 'bullish'
	}
	if prev_close > prev_ema && last_close < ema {
		return 'bearish'
	}
	return ''
}

// cross_fresh mirrors technical.crossBlock: scan suffixes of the
// series (newest first, up to 5 bars back) for the freshest cross.
// Returns ('golden', bars_ago), ('death', bars_ago), or ('', -1).
pub fn cross_fresh(closes []f64, period int) (string, int) {
	mut limit := 5
	max_k := closes.len - period
	if limit > max_k {
		limit = max_k
	}
	for k in 0 .. limit {
		kind := ema_cross_latest(closes[..closes.len - k], period)
		if kind == 'bullish' {
			return 'golden', k
		}
		if kind == 'bearish' {
			return 'death', k
		}
	}
	return '', -1
}
