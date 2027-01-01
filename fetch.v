module main

import json2
import net.http
import time

struct IndodaxRow {
	time   i64 @[json: 'Time']
	open   f64 @[json: 'Open']
	high   f64 @[json: 'High']
	low    f64 @[json: 'Low']
	close  f64 @[json: 'Close']
	volume f64 @[json: 'Volume']
}

fn ymd(sec i64) string {
	// Mirror time.utc_string's conversion: unix timestamps are
	// interpreted in UTC, matching the Go oracle's UTC dates.
	t0 := time.unix(sec)
	t := if t0.location() != none { t0.local_to_utc() } else { t0 }
	mm := if t.month < 10 { '0${t.month}' } else { '${t.month}' }
	dd := if t.day < 10 { '0${t.day}' } else { '${t.day}' }
	return '${t.year}-${mm}-${dd}'
}

fn sort_candles(mut candles []Candle) {
	// Insertion sort by date string (YYYY-MM-DD sorts lexicographically);
	// daily series are a few thousand rows at most.
	for i in 1 .. candles.len {
		mut j := i
		for j > 0 && candles[j - 1].date > candles[j].date {
			tmp := candles[j - 1]
			candles[j - 1] = candles[j]
			candles[j] = tmp
			j--
		}
	}
}

// fetch_indodax_candles ports internal/source/indodax.go (Go),
// minus the DoH transport: GET history_v2 daily candles for
// `native` (e.g. BTCIDR) over the last `days` days, validate
// OHLC > 0, sort ascending, dedup by date keeping the last row.
// json2's lenient decoder accepts the string-or-number Volume.
pub fn fetch_indodax_candles(native string, days int) ![]Candle {
	to := time.now().unix()
	from := to - i64(days) * 86400
	url := 'https://indodax.com/tradingview/history_v2?symbol=${native}&tf=1D&from=${from}&to=${to}'
	resp := http.fetch(method: .get, url: url, header: http.new_header(key: .accept, value: 'application/json'))!
	if resp.status_code != 200 {
		return error('indodax: HTTP ${resp.status_code}')
	}
	body := resp.body.trim_space()
	if body.len == 0 || !body.starts_with('[') {
		return error('indodax: unknown response: ${body[..80]}')
	}
	rows := json2.decode[[]IndodaxRow](body, json2.DecoderOptions{})!
	if rows.len == 0 {
		return error('indodax: no data for ${native}')
	}
	mut candles := []Candle{}
	for r in rows {
		mut sec := r.time
		if sec > 1000000000000 {
			sec /= 1000
		}
		if r.close <= 0 || r.open <= 0 || r.high <= 0 || r.low <= 0 {
			return error('indodax: invalid candle at ${ymd(sec)} (OHLC must be > 0)')
		}
		candles << Candle{
			date:   ymd(sec)
			pair:   native
			open:   r.open
			high:   r.high
			low:    r.low
			close:  r.close
			volume: r.volume
		}
	}
	sort_candles(mut candles)
	return dedup_candles(candles)
}

// dedup_candles collapses same-date rows keeping the last one,
// mirroring the Go sources' dedup pass.
pub fn dedup_candles(candles []Candle) []Candle {
	mut dedup := []Candle{}
	for c in candles {
		if dedup.len > 0 && dedup[dedup.len - 1].date == c.date {
			dedup[dedup.len - 1] = c
		} else {
			dedup << c
		}
	}
	return dedup
}
