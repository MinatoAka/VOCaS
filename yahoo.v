module main

import json2
import net.http
import time

struct YahooMeta {
	symbol    string @[json: 'symbol']
	long_name string @[json: 'longName']
	short_name string @[json: 'shortName']
	gmtoffset i64    @[json: 'gmtoffset']
}

struct YahooQuote {
	open   []?f64 @[json: 'open']
	high   []?f64 @[json: 'high']
	low    []?f64 @[json: 'low']
	close  []?f64 @[json: 'close']
	volume []?f64 @[json: 'volume']
}

struct YahooAdj {
	adjclose []?f64 @[json: 'adjclose']
}

struct YahooIndicators {
	quote    []YahooQuote @[json: 'quote']
	adjclose []YahooAdj   @[json: 'adjclose']
}

struct YahooResult {
	meta       YahooMeta       @[json: 'meta']
	timestamp  []i64           @[json: 'timestamp']
	indicators YahooIndicators @[json: 'indicators']
}

struct YahooError {
	code        string @[json: 'code']
	description string @[json: 'description']
}

struct YahooChart {
	result []YahooResult @[json: 'result']
	err    ?YahooError   @[json: 'error']
}

struct YahooResp {
	chart YahooChart @[json: 'chart']
}

fn at_f64(arr []?f64, i int) f64 {
	if i < 0 || i >= arr.len {
		return 0.0
	}
	if v := arr[i] {
		return v
	}
	return 0.0
}

fn escape_path_segment(s string) string {
	hexd := '0123456789ABCDEF'
	mut out := ''
	for r in s.runes() {
		if (r >= `A` && r <= `Z`) || (r >= `a` && r <= `z`) || (r >= `0` && r <= `9`)
			|| r == `-` || r == `.` || r == `_` || r == `~` {
			out += r.str()
		} else {
			for b in r.str().bytes() {
				hi := int(b >> 4)
				lo := int(b & 15)
				out += '%' + hexd[hi..hi + 1] + hexd[lo..lo + 1]
			}
		}
	}
	return out
}

// yahoo_to_candles converts a Yahoo chart response body to candles,
// mirroring internal/source/yahoo.go fetch(): skip non-positive
// closes, scale OHLC by adjclose/close so splits keep continuity,
// date in the exchange timezone (meta gmtoffset), sort + dedup.
pub fn yahoo_to_candles(body string, native string) ![]Candle {
	resp := json2.decode[YahooResp](body, json2.DecoderOptions{})!
	if e := resp.chart.err {
		if e.code == 'Not Found' || e.description.contains('No data found') {
			return error('yahoo: no data for ${native}')
		}
		return error('yahoo: ${e.description} (${e.code})')
	}
	if resp.chart.result.len == 0 {
		return error('yahoo: no data for ${native}')
	}
	res := resp.chart.result[0]
	if res.timestamp.len == 0 || res.indicators.quote.len == 0 {
		return error('yahoo: no data for ${native}')
	}
	quote := res.indicators.quote[0]
	mut adj := []?f64{}
	if res.indicators.adjclose.len > 0 {
		adj = res.indicators.adjclose[0].adjclose
	}
	mut candles := []Candle{}
	for i, ts in res.timestamp {
		close_raw := at_f64(quote.close, i)
		if close_raw <= 0 {
			continue
		}
		mut factor := 1.0
		a := at_f64(adj, i)
		if a > 0 {
			factor = a / close_raw
		}
		if factor <= 0 {
			factor = 1.0
		}
		mut open := at_f64(quote.open, i)
		if open <= 0 {
			open = close_raw
		}
		mut high := at_f64(quote.high, i)
		if high <= 0 {
			high = close_raw
		}
		mut low := at_f64(quote.low, i)
		if low <= 0 {
			low = close_raw
		}
		candles << Candle{
			date:   ymd(ts + res.meta.gmtoffset)
			pair:   native
			open:   open * factor
			high:   high * factor
			low:    low * factor
			close:  close_raw * factor
			volume: at_f64(quote.volume, i)
		}
	}
	if candles.len == 0 {
		return error('yahoo: no data for ${native}')
	}
	sort_candles(mut candles)
	return dedup_candles(candles)
}

const yahoo_user_agent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36'

// prime_yahoo_cookies GETs the Yahoo homepage and collects its
// Set-Cookie pairs. Verified live (2027-01-01): without a primed
// session cookie Yahoo answers 429 on the chart endpoint from this
// network, with one it answers 200 — the Go oracle gets the same
// effect from its browser transport's cookie session.
fn prime_yahoo_cookies() map[string]string {
	mut cookies := map[string]string{}
	resp := http.fetch(method: .get, url: 'https://finance.yahoo.com/', user_agent: yahoo_user_agent) or {
		return cookies
	}
	for sc in resp.header.values(.set_cookie) {
		pair := sc.split(';')[0]
		kv := pair.split('=')
		if kv.len >= 2 {
			cookies[kv[0].trim_space()] = kv[1..].join('=')
		}
	}
	return cookies
}

// fetch_yahoo_candles ports Yahoo.Candles: query1 first, query2 on
// failure (no-data errors are terminal), browser-like UA header.
// The Go DoH/browser transport is intentionally not ported; the
// cookie priming above replaces its session-cookie role.
pub fn fetch_yahoo_candles(native string, days int) ![]Candle {
	to := time.now().unix()
	from := to - i64(days) * 86400
	escaped := escape_path_segment(native)
	cookies := prime_yahoo_cookies()
	mut last_err := error('yahoo: unreachable')
	for base in ['https://query1.finance.yahoo.com/v8/finance/chart', 'https://query2.finance.yahoo.com/v8/finance/chart'] {
		url := '${base}/${escaped}?interval=1d&period1=${from}&period2=${to}&includeAdjustedClose=true'
		resp := http.fetch(method: .get, url: url, user_agent: yahoo_user_agent, cookies: cookies) or {
			last_err = err
			continue
		}
		if resp.status_code != 200 {
			last_err = error('yahoo: HTTP ${resp.status_code}')
			continue
		}
		candles := yahoo_to_candles(resp.body, native) or {
			if err.msg().contains('no data') {
				return err
			}
			last_err = err
			continue
		}
		return candles
	}
	return last_err
}
