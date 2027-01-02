module main

// Profile mirrors internal/config.Profile defaults (Go oracle):
// indicator parameters per market family.
pub struct Profile {
pub mut:
	name           string
	symbols        []string
	sma_periods    []int
	ema_fast       int
	ema_slow       int
	sr_weeks       int
	sr_tol_pct     f64
	sr_cluster_pct f64
	chart_days     int
	season_years   int
	cache_ttl_min  int
}

// profile_for returns the default profile for a market.
pub fn profile_for(market string) Profile {
	match market {
		'idx', 'us' {
			return Profile{
				name:           market
				symbols:        if market == 'idx' { ['BBCA.JK', 'BBRI.JK', 'TLKM.JK'] } else { ['AAPL', 'MSFT', 'NVDA'] }
				sma_periods:    [20, 50, 200]
				ema_fast:       20
				ema_slow:       50
				sr_weeks:       52
				sr_tol_pct:     1.0
				sr_cluster_pct: 1.0
				chart_days:     90
				season_years:   5
				cache_ttl_min:  60
			}
		}
		else {
			return Profile{
				name:           'crypto'
				symbols:        ['BTC/IDR', 'ETH/IDR', 'SOL/IDR']
				sma_periods:    [20, 50, 200]
				ema_fast:       20
				ema_slow:       50
				sr_weeks:       52
				sr_tol_pct:     2.0
				sr_cluster_pct: 2.0
				chart_days:     90
				season_years:   5
				cache_ttl_min:  5
			}
		}
	}
}
