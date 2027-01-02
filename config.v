module main

import json2
import os

// RawProfile mirrors the Go rawProfile JSON shape (omitempty
// semantics: zero/absent fields keep the built-in defaults).
struct RawProfile {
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
	market       string                  @[json: 'market']
	theme        string                  @[json: 'theme']
	history_days int                     @[json: 'history_days']
	profiles     map[string]RawProfile @[json: 'profiles']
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
