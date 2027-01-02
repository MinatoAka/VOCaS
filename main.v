module main

import os

fn fmt_opt(v ?f64) string {
	if x := v {
		return '${x:.2f}'
	}
	return 'n/a'
}

fn main() {
	mut active := ''
	mut symbol := 'BTC'
	mut want_tui := true
	mut config_path := 'config.json'
	args := os.args[1..]
	mut ai := 0
	for ai < args.len {
		a := args[ai]
		match a {
			'--plain' { want_tui = false }
			'--tui' { want_tui = true }
			'--help', '-h' {
				println('VOCaS — Vlang Open Crypto and Stock (research port of NewChronos)')
				println('usage: vocas [symbol] [--tui|--plain] [--idx|--us|--crypto] [--config PATH]')
				println('  symbol   BTC (default), BBCA.JK, AAPL, BTC/USDT, ...')
				println('  --tui    interactive terminal UI (default mode)')
				println('  --plain  text report and exit')
				exit(0)
			}
			'--idx' { active = 'idx' }
			'--us' { active = 'us' }
			'--crypto' { active = 'crypto' }
			'--config' {
				ai++
				if ai < args.len {
					config_path = args[ai]
				}
			}
			else { symbol = a }
		}
		ai++
	}
	cfg := load_user_config(config_path)
	if active.len == 0 {
		active = cfg.market
	}
	sym := parse_symbol_for(active, symbol) or {
		eprintln('error: ${err}')
		exit(1)
	}
	prof := profile_from_config(cfg, sym.market)
	if want_tui {
		// TUI opens immediately; candles load in the background
		// (cache hit or network fetch via the palette refresh task).
		run_tui(sym, prof, config_days(cfg), cfg.theme, cfg, config_path)!
		return
	}
	candles := fetch_candles(sym, config_days(cfg), prof) or {
		eprintln('error: ${err}')
		exit(1)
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
	resists, supports, weeks, sr_ok := sr_block(candles, prof)
	if sr_ok {
		println('')
		println('S&R weekly · ${weeks} weeks · tol ${prof.sr_tol_pct:.1f}% · cluster ${prof.sr_cluster_pct:.1f}%')
		for i, r in resists {
			dist := (r.price / last.close - 1) * 100
			println('  R${i + 1} ${r.price:.0f} (${signed1(dist)}%) touches ${r.count}x')
		}
		println('  now ${last.close:.0f}')
		for i, s in supports {
			dist := (s.price / last.close - 1) * 100
			println('  S${i + 1} ${s.price:.0f} (${signed1(dist)}%) touches ${s.count}x')
		}
	} else {
		println('S&R weekly: n/a')
	}
	season_rows, months_total, season_ok := seasonality(candles, prof.season_years)
	if season_ok {
		println('')
		println('Seasonality · ${prof.season_years} years · ${months_total} months')
		for r in season_rows {
			println('${r.name} μ ${signed1(r.mean_pct)}% m ${signed1(r.med_pct)}% win ${r.win_pct:.0f}% n=${r.n}')
		}
	}
}

fn signed1(v f64) string {
	if v >= 0 {
		return '+${v:.1f}'
	}
	return '${v:.1f}'
}
