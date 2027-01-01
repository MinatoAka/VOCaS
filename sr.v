module main

// days_from_civil is Howard Hinnant's algorithm (days since
// 1970-01-01); integer division here only sees modern dates.
fn days_from_civil(y int, m int, d int) int {
	mut yy := y
	if m <= 2 {
		yy--
	}
	era := if yy >= 0 { yy / 400 } else { (yy - 399) / 400 }
	yoe := yy - era * 400
	mp := if m > 2 { m - 3 } else { m + 9 }
	doy := (153 * mp + 2) / 5 + d - 1
	doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
	return era * 146097 + doe - 719468
}

fn civil_from_days(z_in int) (int, int, int) {
	z := z_in + 719468
	mut era := z / 146097
	if z < 0 {
		era = (z - 146096) / 146097
	}
	doe := z - era * 146097
	yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
	mut y := yoe + era * 400
	doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
	mp := (5 * doy + 2) / 153
	d := doy - (153 * mp + 2) / 5 + 1
	m := if mp < 10 { mp + 3 } else { mp - 9 }
	if m <= 2 {
		y++
	}
	return y, m, d
}

fn date_parts(date string) (int, int, int) {
	return date[..4].int(), date[5..7].int(), date[8..10].int()
}

fn fmt_date(y int, m int, d int) string {
	mm := if m < 10 { '0${m}' } else { '${m}' }
	dd := if d < 10 { '0${d}' } else { '${d}' }
	return '${y}-${mm}-${dd}'
}

fn is_leap(y int) bool {
	return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
}

fn days_in_month(y int, m int) int {
	match m {
		2 {
			return if is_leap(y) { 29 } else { 28 }
		}
		4, 6, 9, 11 {
			return 30
		}
		else {
			return 31
		}
	}
}

fn week_start(date string) string {
	y, m, d := date_parts(date)
	days := days_from_civil(y, m, d)
	// 1970-01-01 was a Thursday; Monday = 0 offset.
	offset := ((days + 3) % 7 + 7) % 7
	wy, wm, wd := civil_from_days(days - offset)
	return fmt_date(wy, wm, wd)
}

fn week_end(monday string) string {
	y, m, d := date_parts(monday)
	wy, wm, wd := civil_from_days(days_from_civil(y, m, d) + 6)
	return fmt_date(wy, wm, wd)
}

fn normalized_sorted(rows []Candle) []Candle {
	mut sorted := rows.clone()
	sort_candles(mut sorted)
	return dedup_candles(sorted)
}

// aggregate_weekly ports chronos-calc AggregateWeekly: daily
// candles grouped Mon..Sun, dated by the Monday, OHLCV combined.
pub fn aggregate_weekly(rows []Candle) []Candle {
	norm := normalized_sorted(rows)
	mut out := []Candle{}
	mut cur_end := ''
	for r in norm {
		if out.len == 0 || r.date > cur_end {
			start := week_start(r.date)
			cur_end = week_end(start)
			mut c := r
			c.date = start
			out << c
			continue
		}
		if r.high > out[out.len - 1].high {
			out[out.len - 1].high = r.high
		}
		if r.low < out[out.len - 1].low {
			out[out.len - 1].low = r.low
		}
		out[out.len - 1].close = r.close
		out[out.len - 1].volume += r.volume
	}
	return out
}

// SRLevel is one clustered support/resistance level (chronos-calc
// SRLevel): representative price and touch count.
pub struct SRLevel {
pub mut:
	price f64
	count int
}

fn sort_f64(mut v []f64) {
	for i in 1 .. v.len {
		mut j := i
		for j > 0 && v[j - 1] > v[j] {
			tmp := v[j - 1]
			v[j - 1] = v[j]
			v[j] = tmp
			j--
		}
	}
}

fn cluster_levels(prices []f64, cluster_frac f64) []SRLevel {
	if prices.len == 0 {
		return []SRLevel{}
	}
	mut sorted := prices.clone()
	sort_f64(mut sorted)
	tolerance := 1.0 + cluster_frac
	mut levels := []SRLevel{}
	mut cur_min := sorted[0]
	mut cur_max := sorted[0]
	mut cur_count := 1
	for i in 1 .. sorted.len {
		p := sorted[i]
		if p <= cur_min * tolerance {
			if p > cur_max {
				cur_max = p
			}
			cur_count++
		} else {
			levels << SRLevel{
				price: (cur_min + cur_max) / 2
				count: cur_count
			}
			cur_min = p
			cur_max = p
			cur_count = 1
		}
	}
	levels << SRLevel{
		price: (cur_min + cur_max) / 2
		count: cur_count
	}
	return levels
}

// support_resistance ports chronos-calc SupportResistance with the
// options technical.srBlock passes: window 1, max 2 levels/side,
// min distance = tolerance fraction. Input may be daily or weekly
// candles (aggregated internally like the Go library).
pub fn support_resistance(rows []Candle, tol_frac f64, cluster_frac f64) ([]SRLevel, []SRLevel, f64, int) {
	weekly := aggregate_weekly(rows)
	if weekly.len < 10 || rows.len == 0 {
		return []SRLevel{}, []SRLevel{}, 0.0, weekly.len
	}
	norm := normalized_sorted(rows)
	current := norm[norm.len - 1].close
	window := 1
	mut swing_highs := []f64{}
	mut swing_lows := []f64{}
	for i in window .. weekly.len - window {
		is_high := weekly[i].high > weekly[i - 1].high && weekly[i].high > weekly[i + 1].high
		is_low := weekly[i].low < weekly[i - 1].low && weekly[i].low < weekly[i + 1].low
		if is_high {
			swing_highs << weekly[i].high
		}
		if is_low {
			swing_lows << weekly[i].low
		}
	}
	min_distance := current * tol_frac
	mut resistances := []SRLevel{}
	for r in cluster_levels(swing_highs, cluster_frac) {
		if r.price > current + min_distance {
			resistances << r
		}
	}
	mut supports_all := []SRLevel{}
	for s in cluster_levels(swing_lows, cluster_frac) {
		if s.price < current - min_distance {
			supports_all << s
		}
	}
	// supports ascending -> reverse so nearest is first
	mut supports := []SRLevel{}
	for i := supports_all.len - 1; i >= 0; i-- {
		supports << supports_all[i]
	}
	if resistances.len > 2 {
		resistances = resistances[..2]
	}
	if supports.len > 2 {
		supports = supports[..2]
	}
	return resistances, supports, current, weekly.len
}

// sr_block mirrors technical.srBlock: profile tolerance
// adjustments, weekly lookback slicing, then level extraction.
// Returns ok=false when there are fewer than 10 weekly candles.
pub fn sr_block(candles []Candle, prof Profile) ([]SRLevel, []SRLevel, int, bool) {
	weeks := if prof.sr_weeks <= 0 { 52 } else { prof.sr_weeks }
	mut tol := prof.sr_tol_pct
	if tol <= 0 {
		tol = 2.0
	}
	if tol < 1.0 {
		tol = 1.0
	}
	mut cluster := prof.sr_cluster_pct
	if cluster <= 0 {
		cluster = tol
	}
	if cluster < 1.0 {
		cluster = 1.0
	}
	weekly := aggregate_weekly(candles)
	if weekly.len < 10 {
		return []SRLevel{}, []SRLevel{}, weekly.len, false
	}
	lookback := if weeks > weekly.len { weekly.len } else { weeks }
	sliced := weekly[weekly.len - lookback..]
	resistances, supports, _, weeks_count := support_resistance(sliced, tol / 100.0, cluster / 100.0)
	return resistances, supports, weeks_count, true
}
