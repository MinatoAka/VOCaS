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
