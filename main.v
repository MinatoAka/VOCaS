module main

import os

// parse_symbol maps a user symbol to its Indodax native pair.
// 'BTC' -> BTCIDR, 'BTC/USDT' and 'BTCUSDT' -> BTCUSDT.
fn parse_symbol(arg string) (string, string, string) {
	s := arg.to_upper().replace('/', '')
	mut quote := 'IDR'
	mut base := s
	if s.ends_with('USDT') {
		quote = 'USDT'
		base = s[..s.len - 4]
	} else if s.ends_with('IDR') {
		base = s[..s.len - 3]
	}
	return base, quote, '${base}${quote}'
}

fn fmt_opt(v ?f64) string {
	if x := v {
		return '${x:.2f}'
	}
	return 'n/a'
}

fn main() {
	args := os.args[1..].filter(it != '--plain')
	sym := if args.len > 0 { args[0] } else { 'BTC' }
	base, quote, native := parse_symbol(sym)
	candles := fetch_indodax_candles(native, 1855) or {
		eprintln('error: ${err}')
		exit(1)
	}
	closes := candles.map(it.close)
	last := candles[candles.len - 1]
	println('VOCaS plain report — ${base}/${quote} (Indodax, daily)')
	println('candles: ${candles.len} (${candles[0].date} .. ${last.date})')
	println('last close (${last.date}): ${last.close:.2f}')
	println('SMA20: ${fmt_opt(sma_last(closes, 20))}')
	println('SMA50: ${fmt_opt(sma_last(closes, 50))}')
	println('SMA200: ${fmt_opt(sma_last(closes, 200))}')
	_, ema20 := ema_last_two(closes, 20)
	_, ema50 := ema_last_two(closes, 50)
	trend := ema_trend(closes, 20, 50)
	println('EMA20: ${ema20:.2f}  EMA50: ${ema50:.2f}  trend: ${trend}')
	kind, ago := cross_fresh(closes, 20)
	side := if last.close >= ema20 { 'above' } else { 'below' }
	if kind.len > 0 {
		println('cross: ${kind} ${ago} bar(s) ago, price ${side} EMA20')
	} else {
		println('cross: none within 5 bars, price ${side} EMA20')
	}
}
