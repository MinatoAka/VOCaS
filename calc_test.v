module main

fn test_sma_last_period_mean() {
	vals := [1.0, 2.0, 3.0, 4.0, 5.0]
	assert (sma_last(vals, 3) or { -1.0 }) == 4.0
	assert (sma_last(vals, 5) or { -1.0 }) == 3.0
	// not enough data / invalid period -> none
	assert (sma_last(vals, 6) or { -1.0 }) == -1.0
	assert (sma_last(vals, 0) or { -1.0 }) == -1.0
}

fn test_ema_seed_and_recurrence() {
	// period 3 over [1,2,3,4,5]: seed = 2, k = 0.5 ->
	// series [2,2,2,3,4]
	s := ema_series([1.0, 2.0, 3.0, 4.0, 5.0], 3)
	assert s.len == 5
	assert s[0] == 2.0 && s[2] == 2.0 && s[3] == 3.0 && s[4] == 4.0
	prev, last := ema_last_two([1.0, 2.0, 3.0, 4.0, 5.0], 3)
	assert prev == 3.0 && last == 4.0
	assert ema_series([1.0, 2.0], 3).len == 0
}

fn test_ema_trend_directions() {
	up := [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0]
	assert ema_trend(up, 2, 4) == 'Bullish'
	down := [10.0, 9.0, 8.0, 7.0, 6.0, 5.0, 4.0, 3.0, 2.0, 1.0]
	assert ema_trend(down, 2, 4) == 'Bearish'
	assert ema_trend([1.0, 2.0], 2, 4) == ''
}

fn test_ema_cross_strict() {
	// period 3, closes [20,18,16,14,30]: EMA seed 18, then 16,
	// then 23. Prev close 14 < prev EMA 16 and last 30 > 23.
	assert ema_cross_latest([20.0, 18.0, 16.0, 14.0, 30.0], 3) == 'bullish'
	// mirror: falling through from above
	assert ema_cross_latest([10.0, 12.0, 14.0, 16.0, 5.0], 3) == 'bearish'
	// steady series never crosses
	assert ema_cross_latest([7.0, 7.0, 7.0, 7.0, 7.0], 3) == ''
	kind, ago := cross_fresh([20.0, 18.0, 16.0, 14.0, 30.0], 3)
	assert kind == 'golden' && ago == 0
}
