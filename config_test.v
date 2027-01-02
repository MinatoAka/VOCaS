module main

import os

fn test_load_missing_config_defaults() {
	cfg := load_user_config('/tmp/opencode/vocas-no-such-config.json')
	assert cfg.market == 'crypto'
	assert config_days(cfg) == 1855
	prof := profile_from_config(cfg, 'crypto')
	assert prof.sr_tol_pct == 2.0 && prof.cache_ttl_min == 5
}

fn test_user_config_overrides() {
	path := '${os.temp_dir()}/vocas_config_test.json'
	os.write_file(path, '{"market":"saham","theme":"light","history_days":900,"profiles":{"crypto":{"sr_tolerance_pct":1,"ema_fast":9,"sr_cluster_tolerance_pct":2.5},"stock":{"ema_slow":60}}}') or {
		panic(err)
	}
	cfg := load_user_config(path)
	assert cfg.market == 'idx'
	assert cfg.theme == 'light'
	assert config_days(cfg) == 900
	crypto := profile_from_config(cfg, 'crypto')
	assert crypto.sr_tol_pct == 1.0 && crypto.ema_fast == 9
	assert crypto.sr_cluster_pct == 2.5
	// absent fields keep NewChronos defaults
	assert crypto.ema_slow == 50 && crypto.cache_ttl_min == 5
	stock := profile_from_config(cfg, 'idx')
	assert stock.ema_slow == 60 && stock.ema_fast == 20
	os.rm(path) or {}
}

fn test_persist_roundtrip_preserves_fields() {
	dir := os.join_path(os.temp_dir(), 'vocas_persist_test')
	os.mkdir_all(dir) or { panic(err) }
	defer {
		os.rmdir_all(dir) or {}
	}
	path := os.join_path(dir, 'config.json')
	os.write_file(path, '{"market":"crypto","profile":"crypto","theme":"dark","history_days":1855,"http_timeout_seconds":9,"keys":{"leader":"ctrl+z"},"profiles":{"crypto":{"symbols":["BTC/IDR"],"chart_days":90},"stock":{"symbols":["BBCA.JK"]}}}') or {
		panic(err)
	}
	assert save_theme_cfg(path, 'nord')
	assert set_chart_days_cfg(path, 'crypto', 120)
	assert merge_symbols_cfg(path, 'crypto', ['DOGE/IDR', 'BTC/IDR'])
	assert merge_symbols_cfg(path, 'idx', ['BBCA'])
	raw := load_raw(path) or { panic('load_raw after persist') }
	assert raw.theme == 'nord'
	assert raw.profile == 'crypto'
	assert raw.http_timeout_seconds == 9
	assert raw.keys['leader'] == 'ctrl+z'
	assert raw.profiles['crypto'].chart_days == 120
	assert raw.profiles['crypto'].symbols == ['BTC/IDR', 'DOGE/IDR']
	// idx dedupe is by parsed native: BBCA == BBCA.JK
	assert raw.profiles['stock'].symbols.len == 1
	assert merge_symbols_cfg(path, 'idx', ['BBCA.JK'])
	raw2 := load_raw(path) or { panic('load_raw 2') }
	assert raw2.profiles['stock'].symbols.len == 1
	assert remove_symbol_cfg(path, 'crypto', 'DOGE/IDR')
	raw3 := load_raw(path) or { panic('load_raw 3') }
	assert raw3.profiles['crypto'].symbols == ['BTC/IDR']
	// decoded-broken file must never be overwritten
	bad := os.join_path(dir, 'bad.json')
	os.write_file(bad, '{broken') or { panic(err) }
	assert !save_theme_cfg(bad, 'light')
	assert os.read_file(bad) or { '' } == '{broken'
}
