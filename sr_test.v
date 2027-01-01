module main

fn test_week_start_monday() {
	assert week_start('2027-01-01') == '2026-12-28' // Friday -> Monday
	assert week_start('2026-12-28') == '2026-12-28' // already Monday
	assert week_start('2027-01-03') == '2026-12-28' // Sunday -> Monday
	assert week_end('2026-12-28') == '2027-01-03'
	assert is_month_end('2026-02-28')
	assert !is_month_end('2026-02-27')
	assert days_in_month(2024, 2) == 29
}

fn test_aggregate_weekly_combines() {
	daily := [
		Candle{ date: '2026-12-28', open: 100.0, high: 110.0, low: 95.0, close: 105.0, volume: 1.0 },
		Candle{ date: '2026-12-29', open: 105.0, high: 115.0, low: 100.0, close: 112.0, volume: 2.0 },
		Candle{ date: '2026-12-30', open: 112.0, high: 113.0, low: 90.0, close: 92.0, volume: 3.0 },
		Candle{ date: '2027-01-04', open: 92.0, high: 99.0, low: 91.0, close: 98.0, volume: 4.0 },
	]
	w := aggregate_weekly(daily)
	assert w.len == 2
	assert w[0].date == '2026-12-28'
	assert w[0].open == 100.0 && w[0].high == 115.0 && w[0].low == 90.0
	assert w[0].close == 92.0 && w[0].volume == 6.0
	assert w[1].date == '2027-01-04'
}

fn weekly_candle(date string, high f64, low f64, close f64) Candle {
	return Candle{
		date:  date
		open:  close
		high:  high
		low:   low
		close: close
	}
}

fn test_support_resistance_swings_cluster() {
	rows := [
		weekly_candle('2026-11-02', 100.0, 90.0, 95.0),
		weekly_candle('2026-11-09', 110.0, 95.0, 105.0),
		weekly_candle('2026-11-16', 105.0, 85.0, 100.0),
		weekly_candle('2026-11-23', 120.0, 100.0, 115.0),
		weekly_candle('2026-11-30', 115.0, 80.0, 90.0),
		weekly_candle('2026-12-07', 118.0, 92.0, 110.0),
		weekly_candle('2026-12-14', 112.0, 88.0, 100.0),
		weekly_candle('2026-12-21', 109.0, 96.0, 100.0),
		weekly_candle('2026-12-28', 108.0, 97.0, 102.0),
		weekly_candle('2027-01-04', 107.0, 98.0, 100.0),
		weekly_candle('2027-01-11', 106.0, 99.0, 100.0),
		weekly_candle('2027-01-18', 105.0, 97.0, 100.0),
	]
	resists, supports, current, weeks := support_resistance(rows, 0.02, 0.02)
	assert weeks >= 10
	assert current == 100.0
	// swing highs 110, 118, 120: 118+120 cluster (120 <= 118*1.02)
	// into one level at their midpoint 119 with count 2.
	assert resists.len == 2
	assert resists[0].price == 110.0 && resists[0].count == 1
	assert resists[1].price == 119.0 && resists[1].count == 2
	// swing lows 80, 85, 88: separate clusters at 2%, nearest first
	assert supports.len == 2
	assert supports[0].price == 88.0
	assert supports[1].price == 85.0
}

fn test_seasonality_monthly_returns() {
	mut candles := []Candle{}
	closes := [100.0, 110.0, 99.0, 108.9]
	for i, close in closes {
		m := i + 1
		candles << Candle{
			date:  fmt_date(2025, m, days_in_month(2025, m))
			close: close
		}
	}
	// partial current month must be dropped by segment rules
	candles << Candle{ date: '2025-05-15', close: 50.0 }
	rows, total, ok := seasonality(candles, 5)
	assert ok
	assert total == 3
	mut feb := SeasonRow{}
	mut mar := SeasonRow{}
	for r in rows {
		if r.month == 2 {
			feb = r
		}
		if r.month == 3 {
			mar = r
		}
	}
	assert feb.n == 1 && feb.mean_pct == 10.0 && feb.win_pct == 100.0
	assert mar.mean_pct == -10.0 && mar.win_pct == 0.0
}
