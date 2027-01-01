module main

// SeasonRow is one calendar month's return statistics, in percent
// (mirrors report.SeasonRow after Go's fraction→percent conversion).
pub struct SeasonRow {
pub mut:
	month    int
	name     string
	mean_pct f64
	med_pct  f64
	win_pct  f64
	n        int
}

fn round2_pct(frac f64) f64 {
	p := frac * 10000.0
	if p >= 0 {
		return f64(int(p + 0.5)) / 100.0
	}
	return -f64(int(-p + 0.5)) / 100.0
}

fn month_index(key string) int {
	y, m, _ := date_parts('${key}-01')
	return y * 12 + m
}

fn is_month_end(date string) bool {
	y, m, d := date_parts(date)
	return d == days_in_month(y, m)
}

fn trim_season_years(rows []Candle, years int) []Candle {
	if rows.len == 0 {
		return rows
	}
	ly, lm, ld := date_parts(rows[rows.len - 1].date)
	mut fy := ly
	mut fm := lm
	// fullEnd: last day of last month, or of the previous month
	// when the last candle is mid-month (mirrors Go time.Date
	// month-overflow semantics without the Dec-31 trap).
	if ld < days_in_month(ly, lm) {
		fm--
		if fm == 0 {
			fm = 12
			fy--
		}
	}
	total := fy * 12 + (fm - 1) - years * 12
	base_y := total / 12
	base_m := total % 12 + 1
	start := fmt_date(base_y, base_m, 1)
	mut i := 0
	for i < rows.len && rows[i].date < start {
		i++
	}
	return rows[i..]
}

struct MonthSeg {
pub mut:
	key  string
	m    int
	last string
	c    f64
}

// seasonality ports chronos-calc Seasonality over the trimmed
// window (technical.trimSeasonYears + library rules): partial
// first/last months dropped, returns only between consecutive
// calendar months. The Go library's 365-row minimum is not
// enforced here (deviation noted in README); the segment rules
// still guard the statistics. Returns rows sorted by mean desc
// (display order) plus the total month count.
pub fn seasonality(rows []Candle, years int) ([]SeasonRow, int, bool) {
	norm := normalized_sorted(trim_season_years(normalized_sorted(rows), years))
	if norm.len < 2 {
		return []SeasonRow{}, 0, false
	}
	mut segs := []MonthSeg{}
	for c in norm {
		key := c.date[..7]
		if segs.len == 0 || segs[segs.len - 1].key != key {
			_, m, _ := date_parts(c.date)
			segs << MonthSeg{
				key:  key
				m:    m
				last: c.date
				c:    c.close
			}
		} else {
			segs[segs.len - 1].last = c.date
			segs[segs.len - 1].c = c.close
		}
	}
	if segs.len > 0 && !is_month_end(segs[0].last) {
		segs = segs[1..]
	}
	if segs.len > 0 && !is_month_end(segs[segs.len - 1].last) {
		segs = segs[..segs.len - 1]
	}
	if segs.len < 2 {
		return []SeasonRow{}, 0, false
	}
	mut by_month := map[int][]f64{}
	mut total := 0
	for i in 1 .. segs.len {
		if month_index(segs[i].key) != month_index(segs[i - 1].key) + 1 {
			continue
		}
		prev := segs[i - 1].c
		ret := (segs[i].c - prev) / prev
		m := segs[i].m
		if m !in by_month {
			by_month[m] = []f64{}
		}
		by_month[m] << ret
		total++
	}
	if total == 0 {
		return []SeasonRow{}, 0, false
	}
	names := ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
	mut out := []SeasonRow{}
	for m in 1 .. 13 {
		if m !in by_month {
			continue
		}
		mut arr := by_month[m].clone()
		sort_f64(mut arr)
		mut sum := 0.0
		mut wins := 0
		for v in arr {
			sum += v
			if v > 0 {
				wins++
			}
		}
		n := arr.len
		median := if n % 2 == 1 { arr[(n - 1) / 2] } else { (arr[n / 2 - 1] + arr[n / 2]) / 2 }
		out << SeasonRow{
			month:    m
			name:     names[m - 1]
			mean_pct: round2_pct(sum / f64(n))
			med_pct:  round2_pct(median)
			win_pct:  round2_pct(f64(wins) / f64(n))
			n:        n
		}
	}
	// insertion sort by mean desc (display order in the Go report)
	for i in 1 .. out.len {
		mut j := i
		for j > 0 && out[j - 1].mean_pct < out[j].mean_pct {
			tmp := out[j - 1]
			out[j - 1] = out[j]
			out[j] = tmp
			j--
		}
	}
	return out, total, true
}
