module main

import os
import time

fn cache_file_path(native string) string {
	mut safe := ''
	for r in native.runes() {
		if (r >= `A` && r <= `Z`) || (r >= `a` && r <= `z`) || (r >= `0` && r <= `9`)
			|| r == `-` || r == `.` || r == `_` {
			safe += r.str()
		} else {
			safe += '_'
		}
	}
	return '${os.home_dir()}/.cache/vocas/${safe}.txt'
}

fn load_cache(path string) ?[]Candle {
	content := os.read_file(path) or { return none }
	lines := content.split('\n')
	if lines.len < 2 {
		return none
	}
	fetched_at := i64(lines[0].int())
	if time.now().unix() - fetched_at < 0 {
		return none
	}
	mut candles := []Candle{}
	for line in lines[1..] {
		if line.len == 0 {
			continue
		}
		p := line.split(',')
		if p.len != 6 {
			return none
		}
		candles << Candle{
			date:   p[0]
			open:   p[1].f64()
			high:   p[2].f64()
			low:    p[3].f64()
			close:  p[4].f64()
			volume: p[5].f64()
		}
	}
	if candles.len == 0 {
		return none
	}
	return candles
}

fn load_cache_fresh(path string, ttl_min int) ?[]Candle {
	content := os.read_file(path) or { return none }
	lines := content.split('\n')
	if lines.len < 2 {
		return none
	}
	fetched_at := i64(lines[0].int())
	age := time.now().unix() - fetched_at
	if age < 0 || age > i64(ttl_min) * 60 {
		return none
	}
	return load_cache(path)
}

fn save_cache(path string, candles []Candle) {
	os.mkdir_all(os.dir(path), os.MkdirParams{}) or { return }
	mut sb := []string{}
	sb << time.now().unix().str()
	for c in candles {
		sb << '${c.date},${c.open},${c.high},${c.low},${c.close},${c.volume}'
	}
	os.write_file(path, sb.join('\n')) or { return }
}

// fetch_candles routes by market (crypto -> Indodax, else Yahoo)
// behind a small on-disk cache honoring the profile TTL. Deliberate
// deviation from the Go oracle: no DoH transport (see README).
pub fn fetch_candles(sym Symbol, days int, prof Profile) ![]Candle {
	return fetch_candles_mode(sym, days, prof, true)
}

// fetch_candles_mode is fetch_candles with an explicit cache switch:
// use_cache=false forces a network fetch (still saved to disk).
pub fn fetch_candles_mode(sym Symbol, days int, prof Profile, use_cache bool) ![]Candle {
	path := cache_file_path(sym.native)
	if use_cache {
		if cached := load_cache_fresh(path, prof.cache_ttl_min) {
			if cached.len >= 30 {
				return cached
			}
		}
	}
	candles := if sym.market == 'crypto' {
		fetch_indodax_candles(sym.native, days)!
	} else {
		fetch_yahoo_candles(sym.native, days)!
	}
	save_cache(path, candles)
	return candles
}

// cache_age_secs returns the on-disk cache age in seconds,
// or -1 when there is no readable cache file.
fn cache_age_secs(native string) i64 {
	content := os.read_file(cache_file_path(native)) or { return -1 }
	lines := content.split('\n')
	if lines.len == 0 {
		return -1
	}
	age := time.now().unix() - i64(lines[0].int())
	return if age < 0 { -1 } else { age }
}

// cache_age_str formats the on-disk cache age for a symbol
// (sidebar CACHE block / cache info), '—' when no cache file.
fn cache_age_str(native string) string {
	content := os.read_file(cache_file_path(native)) or { return '—' }
	lines := content.split('\n')
	if lines.len == 0 {
		return '—'
	}
	age := time.now().unix() - i64(lines[0].int())
	if age < 0 {
		return '—'
	}
	if age < 60 {
		return '${age}s'
	}
	if age < 3600 {
		return '${age / 60}m'
	}
	if age < 86400 {
		return '${age / 3600}h${(age % 3600) / 60}m'
	}
	return '${age / 86400}d'
}
