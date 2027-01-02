module main

import json2
import os

// RawProfile mirrors the Go rawProfile JSON shape (omitempty
// semantics: zero/absent fields keep the built-in defaults).
struct RawProfile {
pub mut:
	symbols                 []string @[json: 'symbols']
	sma                     []int  @[json: 'sma']
	ema_fast                int    @[json: 'ema_fast']
	ema_slow                int    @[json: 'ema_slow']
	sr_weeks                int    @[json: 'sr_weeks']
	sr_tolerance_pct        f64    @[json: 'sr_tolerance_pct']
	sr_cluster_tolerance_pct ?f64 @[json: 'sr_cluster_tolerance_pct']
	chart_days              int    @[json: 'chart_days']
	season_years            int    @[json: 'season_years']
	cache_ttl_minutes       int    @[json: 'cache_ttl_minutes']
}

struct RawConfig {
pub mut:
	// Field set mirrors oracle rawConfig (config.go) so a typed
	// persist round-trip does not drop known user settings.
	cache                string                @[json: 'cache']
	market               string                @[json: 'market']
	symbols              []string              @[json: 'symbols']
	profile              string                @[json: 'profile']
	theme                string                @[json: 'theme']
	http_timeout_seconds int                   @[json: 'http_timeout_seconds']
	history_days         int                   @[json: 'history_days']
	profiles             map[string]RawProfile @[json: 'profiles']
	keys                 map[string]string     @[json: 'keys']
}

// UserConfig is the loaded user configuration. Defaults follow
// NewChronos's Default(): market crypto, history 1855 days, and
// per-market profiles from profile_for().
pub struct UserConfig {
pub mut:
	market       string = 'crypto'
	theme        string
	history_days int
	profiles     map[string]RawProfile
}

fn normalize_market(raw string) string {
	match raw.to_lower().trim_space() {
		'idx', 'saham' { return 'idx' }
		'us' { return 'us' }
		else { return 'crypto' }
	}
}

// load_user_config reads a NewChronos-compatible config.json.
// Missing or unreadable/invalid files fall back to defaults
// (the research spike does not hard-fail on a broken config).
pub fn load_user_config(path string) UserConfig {
	mut cfg := UserConfig{
		profiles: map[string]RawProfile{}
	}
	text := os.read_file(path) or { return cfg }
	raw := json2.decode[RawConfig](text, json2.DecoderOptions{}) or { return cfg }
	if raw.market.len > 0 {
		cfg.market = normalize_market(raw.market)
	}
	cfg.theme = raw.theme
	cfg.history_days = raw.history_days
	cfg.profiles = raw.profiles
	return cfg
}

// profile_from_config layers the user's per-market profile
// overrides over the NewChronos defaults, field by field.
pub fn profile_from_config(cfg UserConfig, market string) Profile {
	mut prof := profile_for(market)
	pname := match market {
		'idx' { 'stock' }
		'us' { 'us' }
		else { 'crypto' }
	}
	if pname in cfg.profiles {
		raw := cfg.profiles[pname]
		if raw.symbols.len > 0 {
			prof.symbols = raw.symbols
		}
		if raw.sma.len > 0 {
			prof.sma_periods = raw.sma
		}
		if raw.ema_fast > 0 {
			prof.ema_fast = raw.ema_fast
		}
		if raw.ema_slow > 0 {
			prof.ema_slow = raw.ema_slow
		}
		if raw.sr_weeks > 0 {
			prof.sr_weeks = raw.sr_weeks
		}
		if raw.sr_tolerance_pct > 0 {
			prof.sr_tol_pct = raw.sr_tolerance_pct
		}
		if c := raw.sr_cluster_tolerance_pct {
			prof.sr_cluster_pct = c
		}
		if raw.chart_days > 0 {
			prof.chart_days = raw.chart_days
		}
		if raw.season_years > 0 {
			prof.season_years = raw.season_years
		}
		if raw.cache_ttl_minutes > 0 {
			prof.cache_ttl_min = raw.cache_ttl_minutes
		}
	}
	return prof
}

// config_days returns the configured history window or the
// NewChronos default of 1855 days.
pub fn config_days(cfg UserConfig) int {
	return if cfg.history_days > 0 { cfg.history_days } else { 1855 }
}

// profile_config_name maps a market to its config.json profile key.
fn profile_config_name(market string) string {
	return match market {
		'idx' { 'stock' }
		'us' { 'us' }
		else { 'crypto' }
	}
}

// --- Persistence (oracle internal/config/save.go semantics) ---
// Writes go through the typed RawConfig round-trip like the Go
// oracle: fields outside the struct are dropped on rewrite, and a
// file that fails to decode is never overwritten.

fn load_raw(path string) ?RawConfig {
	if !os.exists(path) {
		return RawConfig{ profiles: map[string]RawProfile{} }
	}
	text := os.read_file(path) or { return none }
	return json2.decode[RawConfig](text, json2.DecoderOptions{}) or { return none }
}

fn write_raw(path string, raw RawConfig) bool {
	if path.len == 0 {
		return false
	}
	out := json2.encode[RawConfig](raw)
	os.write_file(path, out + '\n') or { return false }
	return true
}

fn save_theme_cfg(path string, name string) bool {
	mut raw := load_raw(path) or { return false }
	raw.theme = name
	return write_raw(path, raw)
}

fn same_native_for(market string, a string, b string) bool {
	sa := parse_symbol_for(market, a) or { return false }
	sb := parse_symbol_for(market, b) or { return false }
	return sa.native == sb.native
}

// merge_symbols_cfg appends not-yet-present symbols (canonical
// display form) to the market profile's symbols in config.json.
fn merge_symbols_cfg(path string, market string, symbols []string) bool {
	if path.len == 0 || symbols.len == 0 {
		return false
	}
	mut raw := load_raw(path) or { return false }
	if raw.profiles.len == 0 {
		raw.profiles = map[string]RawProfile{}
	}
	pname := profile_config_name(market)
	mut prof := raw.profiles[pname]
	mut changed := false
	for sym in symbols {
		mut found := false
		for s in prof.symbols {
			if same_native_for(market, s, sym) {
				found = true
				break
			}
		}
		if !found {
			mut canon := sym
			if parsed := parse_symbol_for(market, sym) {
				canon = parsed.display()
			}
			prof.symbols << canon
			changed = true
		}
	}
	if !changed {
		return true
	}
	raw.profiles[pname] = prof
	return write_raw(path, raw)
}

fn remove_symbol_cfg(path string, market string, canonical string) bool {
	if path.len == 0 {
		return false
	}
	mut raw := load_raw(path) or { return false }
	if raw.profiles.len == 0 {
		return true
	}
	pname := profile_config_name(market)
	mut prof := raw.profiles[pname]
	mut kept := []string{}
	mut changed := false
	for s in prof.symbols {
		if same_native_for(market, s, canonical) {
			changed = true
			continue
		}
		kept << s
	}
	if !changed {
		return true
	}
	prof.symbols = kept
	raw.profiles[pname] = prof
	return write_raw(path, raw)
}

fn set_chart_days_cfg(path string, profile string, days int) bool {
	if path.len == 0 || profile.len == 0 {
		return false
	}
	mut raw := load_raw(path) or { return false }
	if raw.profiles.len == 0 {
		raw.profiles = map[string]RawProfile{}
	}
	mut prof := raw.profiles[profile]
	prof.chart_days = days
	raw.profiles[profile] = prof
	return write_raw(path, raw)
}
