module main

import os

fn fmt_opt(v ?f64) string {
	if x := v {
		return '${x:.2f}'
	}
	return 'n/a'
}

fn main() {
	mut active := 'crypto'
	mut symbol := 'BTC'
	mut want_tui := false
	for a in os.args[1..] {
		match a {
			'--plain' {}
			'--tui' { want_tui = true }
			'--idx' { active = 'idx' }
			'--us' { active = 'us' }
			'--crypto' { active = 'crypto' }
			else { symbol = a }
		}
	}
	sym := parse_symbol_for(active, symbol) or {
		eprintln('error: ${err}')
		exit(1)
	}
	prof := profile_for(sym.market)
	candles := fetch_candles(sym, 1855, prof) or {
		eprintln('error: ${err}')
		exit(1)
	}
	if want_tui {
		run_tui(sym, prof, candles)!
		return
	}
	closes := candles.map(it.close)
	last := candles[candles.len - 1]
	source_id := if sym.market == 'crypto' { 'Indodax' } else { 'Yahoo' }
	println('VOCaS plain report — ${sym.display()} (${source_id}, daily, profile ${prof.name})')
	println('candles: ${candles.len} (${candles[0].date} .. ${last.date})')
	println('last close (${last.date}): ${last.close:.2f}')
	for p in prof.sma_periods {
		println('SMA${p}: ${fmt_opt(sma_last(closes, p))}')
	}
	_, ema_fast := ema_last_two(closes, prof.ema_fast)
	_, ema_slow := ema_last_two(closes, prof.ema_slow)
	trend := ema_trend(closes, prof.ema_fast, prof.ema_slow)
	println('EMA${prof.ema_fast}: ${ema_fast:.2f}  EMA${prof.ema_slow}: ${ema_slow:.2f}  trend: ${trend}')
	kind, ago := cross_fresh(closes, prof.ema_fast)
	side := if last.close >= ema_fast { 'above' } else { 'below' }
	if kind.len > 0 {
		println('cross: ${kind} ${ago} bar(s) ago, price ${side} EMA${prof.ema_fast}')
	} else {
		println('cross: none within 5 bars, price ${side} EMA${prof.ema_fast}')
	}
}
