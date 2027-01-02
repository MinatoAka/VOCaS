module main

import os
import term
import term.ui as tui
import v_tui.vtui

// TuiState is the VOCaS terminal UI's state (research phase P2):
// the loaded candles, market tabs, the command palette, toast,
// and the active theme.
struct TuiState {
mut:
	sym     Symbol
	prof    Profile
	candles []Candle
	tabs    vtui.TabsState
	palette vtui.CommandPaletteState
	toast   vtui.ToastState
	theme   vtui.Theme
	// theme_name is the registry name (oracle themes); bg/side/up/
	// down/warn mirror the active BuiltTheme for layout painting.
	theme_name string = 'dark'
	bg_root    tui.Color = tui.Color{ r: 31, g: 35, b: 53 }
	bg_side    tui.Color = tui.Color{ r: 36, g: 40, b: 59 }
	up_color   tui.Color = tui.Color{ r: 158, g: 206, b: 106 }
	down_color tui.Color = tui.Color{ r: 247, g: 118, b: 142 }
	warn_color tui.Color = tui.Color{ r: 224, g: 175, b: 104 }
	task    ?&vtui.Task[[]Candle]
	// task_native is the symbol the pending task fetches for, so a
	// late result is never applied to a different current symbol.
	task_native string
	// mem is the in-session candle cache keyed by native symbol:
	// switching back to a loaded symbol is instant, no refetch
	// (oracle tabs keep their loaded report the same way).
	mem map[string][]Candle
	// spark_vals holds ≤24 sampled closes per symbol (chart
	// window) computed once when candles enter mem, so sidebar
	// sparklines are not remapped on every frame.
	spark_vals map[string][]f64
	// EMA chart cache (series + lasts), refreshed in
	// refresh_stats; build_tree falls back to local compute
	// when the key does not match (e.g. bare test states).
	ema_key       string
	ema_fast_s    []f64
	ema_slow_s    []f64
	ema_fast_last f64
	ema_slow_last f64
	// symbols_by_market holds each profile's open-tab symbol list
	// (session entries, seeded from config on first visit);
	// last_native remembers the active tab per market.
	symbols_by_market map[string][]string
	last_native       map[string]string
	// chart_days is the global chart window (oracle chartDays),
	// independent of the fetched history length.
	chart_days  int
	sidebar_on  bool = true
	leader      bool
	// leader_ms is the tick elapsed when leader was pressed;
	// leader expires after 3s like the oracle (keys.go).
	leader_ms i64
	// palette_mode selects the command set: main/symbol/theme/days.
	palette_mode string = 'main'
	theme_before string
	help_open    bool
	help_scroll  int
	// main_scroll offsets the report-lines viewport in the main
	// pane (j/k scroll, oracle report pane behavior).
	main_scroll int
	cfg_path     string
	// log keeps the last 6 action lines (oracle sidebar LOG block).
	log []string
	// source labels where current candles came from
	// (Indodax/Yahoo/cache disk/cache sesi) for sidebar CACHE.
	source      string
	steady_name string
	steady_win  f64
	// Parallel display data for the report pane: S&R distance %
	// and seasonality mean % per rendered line, plus season
	// header/bullet strings built in refresh_stats.
	sr_dists       []f64
	// sr_price_idx is the index of the current-price marker line
	// inside sr_lines (-1 when absent), rendered accent bold.
	sr_price_idx int = -1
	season_means   []f64
	season_months  int
	season_bullets []string
	season_max_abs f64
	last_ms i64
	days    int
	cfg     UserConfig
	symbols []string
	sr_lines []string
	season_lines []string
	term_w  int = 80
	term_h  int = 24
}

// chart_dims picks chart width/height and sidebar visibility from
// the last known terminal size so the layout stays usable on
// narrow phone terminals (sidebar hides below 64 columns).
fn chart_dims(term_w int, term_h int) (int, int, bool) {
	// Chart width scales with the space left after the sidebar
	// (estimated like the sidebar itself), instead of a fixed
	// 48 columns that leaves wide terminals half empty.
	mut side_est := 0
	if term_w >= 64 {
		side_est = side_width(term_w)
	}
	avail := term_w - side_est - 8
	mut w := avail * 4 / 5
	if w < 24 {
		w = 24
	}
	if w > 90 {
		w = 90
	}
	h := if term_h <= 22 { 4 } else if term_h < 30 { 6 } else { 8 }
	return w, h, term_w >= 64
}

// side_width is the sidebar width rule shared by the sidebar
// itself, the chart estimate, and the stats wrapping width.
fn side_width(term_w int) int {
	mut s := term_w / 4
	if s < 20 {
		s = 20
	}
	if s > 30 {
		s = 30
	}
	return s
}

// stats_avail_w is the report pane's text width: terminal width
// minus body padding (2) and main-column padding (2), minus
// the sidebar and row gap when the sidebar is shown.
fn stats_avail_w(st &TuiState) int {
	_, _, show_side := chart_dims(st.term_w, st.term_h)
	mut avail := st.term_w - 4
	if show_side && st.sidebar_on {
		avail -= side_width(st.term_w) + 1
	}
	if avail < 10 {
		avail = 10
	}
	return avail
}

fn last_n(closes []f64, n int) []f64 {
	if closes.len <= n {
		return closes
	}
	return closes[closes.len - n..]
}

fn sysinfo_lines() []string {
	mut lines := []string{}
	platform := if os.exists('/data/data/com.termux') { 'Linux (Termux)' } else { 'Linux' }
	lines << 'OS ${platform}'
	meminfo := os.read_file('/proc/meminfo') or { '' }
	mut total_kb := 0
	mut avail_kb := 0
	for line in meminfo.split('\n') {
		fields := line.fields()
		if fields.len >= 2 && fields[0] == 'MemTotal:' {
			total_kb = fields[1].int()
		}
		if fields.len >= 2 && fields[0] == 'MemAvailable:' {
			avail_kb = fields[1].int()
		}
	}
	if total_kb > 0 {
		lines << 'RAM ${fmt_full(f64((total_kb - avail_kb) / 1024))} / ${fmt_full(f64(total_kb / 1024))} MB'
	}
	cpuinfo := os.read_file('/proc/cpuinfo') or { '' }
	mut cores := 0
	for line in cpuinfo.split('\n') {
		if line.starts_with('processor') {
			cores++
		}
	}
	if cores > 0 {
		lines << 'CPU ${cores} core(s)'
	}
	uptime_raw := os.read_file('/proc/uptime') or { '' }
	if uptime_raw.len > 0 {
		secs := uptime_raw.split(' ')[0].f64()
		lines << 'Uptime ${int(secs) / 3600}h ${(int(secs) % 3600) / 60}m'
	}
	return lines
}

// group_int renders an integer with thousand separators.
fn group_int(n i64, sep string) string {
	neg := n < 0
	a := if neg { -n } else { n }
	digits := '${a}'
	mut out := ''
	for i, ch in digits.runes() {
		if i > 0 && (digits.len - i) % 3 == 0 {
			out += sep
		}
		out += ch.str()
	}
	return if neg { '-${out}' } else { out }
}

fn round_i64(v f64) i64 {
	if v >= 0 {
		return i64(v + 0.5)
	}
	return -i64(-v + 0.5)
}

// fmt_full is the plain official nominal: dot thousand
// separators, no abbreviation (1.234.567.890).
fn fmt_full(v f64) string {
	return group_int(round_i64(v), '.')
}

// fmt_idr is the official rupiah format: 'Rp ' prefix with dot
// thousand separators (Rp 873.250.000).
fn fmt_idr(v f64) string {
	return 'Rp ${group_int(round_i64(v), '.')}'
}

// fmt_usd is the official US dollar format: $ prefix, comma
// thousand separators, two cent decimals ($67,000.50).
fn fmt_usd(v f64) string {
	neg := v < 0
	a := if neg { -v } else { v }
	cents := round_i64(a * 100.0)
	dollars := cents / 100
	rem := cents % 100
	rem_s := if rem < 10 { '0${rem}' } else { '${rem}' }
	sign := if neg { '-' } else { '' }
	return '${sign}$${group_int(dollars, ',')}.${rem_s}'
}

// cur_fmt formats a price in the symbol's quote currency: IDR
// gets rupiah format, everything else (USD/USDT) dollar format.
fn cur_fmt(quote string, v f64) string {
	if quote == 'IDR' {
		return fmt_idr(v)
	}
	return fmt_usd(v)
}

// tnode is a text node with an explicit foreground (theme.fg), so
// light theme text stays readable on the light background.
fn tnode(s string, fg tui.Color) vtui.Node {
	mut n := vtui.text_node(s)
	n.fg = fg
	return n
}

// apply_theme_name resolves a registry theme onto the state.
// Unknown names fall back to 'dark' (oracle NewTheme behavior).
fn apply_theme_name(mut st TuiState, name string) string {
	b := build_theme(name)
	st.theme_name = b.name
	st.theme = b.theme
	st.bg_root = b.bg
	st.bg_side = b.side
	st.up_color = b.up
	st.down_color = b.down
	st.warn_color = b.warn
	st.cfg.theme = b.name
	return b.label
}

fn add_log(mut st TuiState, s string) {
	st.log << s
	for st.log.len > 6 {
		st.log.delete(0)
	}
}

fn next_profile_market(m string) string {
	return match m {
		'crypto' { 'idx' }
		'idx' { 'us' }
		else { 'crypto' }
	}
}

fn profile_label_of(m string) string {
	return match m {
		'idx' { 'IDX' }
		'us' { 'US' }
		else { 'Crypto' }
	}
}

fn spark_str(values []f64, width int) string {
	if width < 4 || values.len < 2 {
		return ''
	}
	levels := '▁▂▃▄▅▆▇█'.runes()
	mut lo := values[0]
	mut hi := values[0]
	for v in values {
		if v < lo {
			lo = v
		}
		if v > hi {
			hi = v
		}
	}
	mut span := hi - lo
	if span <= 0 {
		span = 1.0
	}
	mut out := ''
	for i in 0 .. width {
		idx := i * values.len / width
		mut lvl := int((values[idx] - lo) / span * f64(levels.len - 1))
		if lvl < 0 {
			lvl = 0
		}
		if lvl >= levels.len {
			lvl = levels.len - 1
		}
		out += levels[lvl].str()
	}
	return out
}

// sample_spark_vals reduces the chart-window closes to ≤24
// evenly spaced samples for sidebar sparklines.
fn sample_spark_vals(candles []Candle, chart_days int) []f64 {
	closes := candles.map(it.close)
	window := last_n(closes, chart_days)
	if window.len <= 24 {
		return window
	}
	mut out := []f64{}
	for i in 0 .. 24 {
		out << window[i * (window.len - 1) / 23]
	}
	return out
}

fn store_mem(mut st TuiState, native string, candles []Candle) {
	st.mem[native] = candles
	st.spark_vals[native] = sample_spark_vals(candles, st.chart_days)
}

fn ema_cache_key(st &TuiState) string {
	mut ends := '0|0'
	if st.candles.len > 0 {
		first := st.candles[0].close
		last := st.candles[st.candles.len - 1].close
		ends = '${first:.4f}|${last:.4f}'
	}
	return '${st.candles.len}|${ends}|${st.chart_days}|${st.prof.ema_fast}|${st.prof.ema_slow}'
}

fn refresh_ema_cache(mut st TuiState) {
	key := ema_cache_key(&st)
	if key == st.ema_key {
		return
	}
	closes := st.candles.map(it.close)
	if closes.len == 0 {
		st.ema_fast_s = []
		st.ema_slow_s = []
		st.ema_fast_last = 0.0
		st.ema_slow_last = 0.0
		st.ema_key = key
		return
	}
	st.ema_fast_s = last_n(ema_series(closes, st.prof.ema_fast), st.chart_days)
	st.ema_slow_s = last_n(ema_series(closes, st.prof.ema_slow), st.chart_days)
	_, ef := ema_last_two(closes, st.prof.ema_fast)
	_, es := ema_last_two(closes, st.prof.ema_slow)
	st.ema_fast_last = ef
	st.ema_slow_last = es
	st.ema_key = key
}

fn cache_is_stale(st &TuiState) bool {
	return cache_age_secs(st.sym.native) > i64(st.prof.cache_ttl_min) * 60
}

// cache_info_text mirrors the oracle cacheInfo() flash text.
fn cache_info_text(st &TuiState) string {
	if st.task_native == st.sym.native && st.task != none {
		return 'sedang memuat ${st.sym.native}'
	}
	if st.candles.len == 0 {
		return 'belum ada data: ${st.sym.native}'
	}
	mut src := st.source
	if src.len == 0 {
		src = 'cache'
	}
	return '${st.sym.native} · sumber ${src} · umur ${cache_age_str(st.sym.native)} · ${fmt_full(f64(st.candles.len))} candles'
}

// export_candles writes the current candles to the working
// directory (oracle exports the full report; VOCaS has no Report
// struct, so it exports the candle series).
fn export_candles(mut st TuiState, csv bool) {
	if st.candles.len == 0 {
		st.toast.show('belum ada data untuk diekspor')
		return
	}
	code := st.sym.code.to_lower()
	if csv {
		name := 'vocas_${code}.csv'
		mut sb := ['date,open,high,low,close,volume']
		for c in st.candles {
			sb << '${c.date},${c.open:.2f},${c.high:.2f},${c.low:.2f},${c.close:.2f},${c.volume:.2f}'
		}
		os.write_file(name, sb.join('\n') + '\n') or {
			st.toast.show('gagal ekspor CSV')
			return
		}
		add_log(mut st, 'ekspor ${name}')
		st.toast.show('CSV ditulis: ${name}')
		return
	}
	name := 'vocas_${code}.json'
	mut body := '[\n'
	for i, c in st.candles {
		body += '{"date":"${c.date}","open":${c.open:.2f},"high":${c.high:.2f},"low":${c.low:.2f},"close":${c.close:.2f},"volume":${c.volume:.2f}}'
		if i < st.candles.len - 1 {
			body += ','
		}
		body += '\n'
	}
	body += ']\n'
	os.write_file(name, body) or {
		st.toast.show('gagal ekspor JSON')
		return
	}
	add_log(mut st, 'ekspor ${name}')
	st.toast.show('JSON ditulis: ${name}')
}

// set_chart_days applies the oracle chart-days rule (10..365):
// only the chart window changes, candles stay loaded.
fn set_chart_days(mut st TuiState, n int) {
	if n < 10 || n > 365 {
		st.toast.show('chart days harus 10..365')
		return
	}
	st.chart_days = n
	for native, candles in st.mem {
		st.spark_vals[native] = sample_spark_vals(candles, n)
	}
	if st.cfg_path.len > 0 {
		if !set_chart_days_cfg(st.cfg_path, profile_config_name(st.sym.market), n) {
			add_log(mut st, 'chart days tidak disimpan')
		}
	}
	add_log(mut st, 'chart days: ${n}')
	st.toast.show('chart ${n} candle')
}

fn repeat_str(s string, n int) string {
	mut out := ''
	for _ in 0 .. n {
		out += s
	}
	return out
}

fn get_spaces(n int) string {
	mut s := ''
	for _ in 0 .. n {
		s += ' '
	}
	return s
}

fn sp(text string, fg tui.Color) vtui.Span {
	return vtui.Span{ text: text, fg: fg, has_fg: true }
}

fn spb(text string, fg tui.Color) vtui.Span {
	return vtui.Span{ text: text, fg: fg, has_fg: true, bold: true }
}

// spans_width sums span text widths in runes (all VOCaS stat
// glyphs — arrows, blocks, middots — are single-cell in vtui).
fn spans_width(parts []vtui.Span) int {
	mut w := 0
	for p in parts {
		w += p.text.runes().len
	}
	return w
}

// pack_span_groups lays atomic styled groups (one SMA period,
// one OHLCV field, ...) onto lines no wider than avail, so
// wrapping follows the real pane width instead of terminal
// breakpoints. The first line starts with label; continuation
// lines start with indent. One node per line, so the report
// viewport row accounting stays exact.
fn pack_span_groups(label []vtui.Span, groups [][]vtui.Span, avail int, indent string, gap string, fg tui.Color) []vtui.Node {
	mut lines := []vtui.Node{}
	mut cur := label.clone()
	mut cur_w := spans_width(cur)
	mut has_group := false
	for g in groups {
		gw := spans_width(g)
		gap_w := gap.runes().len
		if has_group && cur_w + gap_w + gw > avail {
			lines << vtui.span_node(cur)
			cur = if indent.len > 0 { [sp(indent, fg)] } else { []vtui.Span{} }
			cur_w = spans_width(cur)
			has_group = false
		}
		if has_group {
			cur << sp(gap, fg)
			cur_w += gap_w
		}
		for s in g {
			cur << s
		}
		cur_w += gw
		has_group = true
	}
	if cur.len > 0 || lines.len == 0 {
		lines << vtui.span_node(cur)
	}
	return lines
}

// wrap_text_lines word-wraps one styled line to avail via
// vtui.wrapped_spans_node and returns the per-line nodes.
fn wrap_text_lines(text string, fg tui.Color, bold bool, avail int) []vtui.Node {
	s := vtui.Span{ text: text, fg: fg, has_fg: true, bold: bold }
	return vtui.wrapped_spans_node([s], avail).children
}

// tabs_line_node renders the market tabs as one styled text row
// (selected tab filled with the accent), instead of the boxed
// three-row tabs widget.
fn tabs_line_node(st &TuiState) vtui.Node {
	names := ['Crypto', 'IDX', 'US']
	mut plain := ''
	mut spans := []vtui.Span{}
	for i, name in names {
		if i > 0 {
			plain += '  '
			spans << vtui.Span{ text: '  ' }
		}
		plain += name
		if i == st.tabs.selected {
			spans << vtui.Span{
				text:   name
				fg:     st.theme.accent
				bg:     st.bg_side
				has_fg: true
				has_bg: true
				bold:   true
			}
		} else {
			spans << vtui.Span{ text: name, fg: st.theme.dim_fg, has_fg: true }
		}
	}
	mut n := vtui.text_node(plain)
	n.spans = spans
	return n
}

fn build_tree(st &TuiState) vtui.Node {
	closes := st.candles.map(it.close)
	window := last_n(closes, st.chart_days)
	last := if st.candles.len > 0 {
		st.candles[st.candles.len - 1]
	} else {
		Candle{ date: '-', close: 0.0 }
	}
	title_text := if st.sym.market == 'crypto' {
		st.sym.display()
	} else {
		cname := suggestion_name(st.sym.market, st.sym.native)
		if cname.len > 0 {
			'${cname} (${st.sym.display()})'
		} else {
			st.sym.display()
		}
	}
	mut title := vtui.text_node(title_text)
	title.fg = st.theme.fg
	title.bold = true
	source_id := if st.sym.market == 'crypto' { 'Indodax' } else { 'Yahoo' }
	// Header/footer are single rows on the root background at
	// every height: full accent bands put white text on a light
	// accent color (poor contrast) and waste vertical space.
	bar_h := 1
	bar_pad := 0
	bg_root := st.bg_root
	bg_side := st.bg_side
	mut brand := vtui.text_node('◆ VOCaS')
	brand.fg = st.theme.accent
	brand.bold = true
	mut header_children := [brand, tabs_line_node(st), title]
	if st.term_w >= 72 {
		mut subtitle := vtui.text_node('${source_id} · profile ${st.prof.name}')
		subtitle.fg = st.theme.dim_fg
		header_children << subtitle
	}
	header := vtui.box(vtui.Layout{
		direction: .row
		height:    bar_h
		padding:   bar_pad
		gap:       2
		align:     .center
	}, bg_root, header_children)

	mut ema_fast := 0.0
	mut ema_slow := 0.0
	if st.ema_key == ema_cache_key(st) && st.ema_key.len > 0 {
		ema_fast = st.ema_fast_last
		ema_slow = st.ema_slow_last
	} else {
		_, ef := vtui_ema_last_two(closes, st.prof.ema_fast)
		_, es := vtui_ema_last_two(closes, st.prof.ema_slow)
		ema_fast = ef
		ema_slow = es
	}
	trend := ema_trend(closes, st.prof.ema_fast, st.prof.ema_slow)
	kind, ago := cross_fresh(closes, st.prof.ema_fast)
	side := if last.close >= ema_fast { 'above' } else { 'below' }
	// The cross line is built with the report lines below.
	// Report lines, grouped with blank separators and semantic
	// colors (labels bold/dim, arrows and distances up/down).
	avail_w := stats_avail_w(st)
	mut rule_w := avail_w
	if rule_w > 48 {
		rule_w = 48
	}
	mut stats := []vtui.Node{}
	if st.candles.len == 0 {
		stats << tnode('Loading ${st.sym.native}…', st.theme.fg)
	} else {
		mut price_parts := [spb(cur_fmt(st.sym.quote, last.close), st.theme.fg)]
		if st.candles.len > 1 {
			prev := st.candles[st.candles.len - 2].close
			if prev > 0 {
				change_pct := (last.close - prev) / prev * 100.0
				ccol := if change_pct >= 0 { st.up_color } else { st.down_color }
				price_parts << sp('  (${signed1(change_pct)}%)', ccol)
			}
		}
		price_parts << sp('  ${last.date}', st.theme.dim_fg)
		stats << vtui.span_node(price_parts)
		mut src := st.source
		if src.len == 0 {
			src = 'cache'
		}
		for ln in wrap_text_lines('${src} · umur ${cache_age_str(st.sym.native)} · ${fmt_full(f64(st.candles.len))} candles · ${st.candles[0].date}..${last.date}', st.theme.dim_fg, false, avail_w) {
			stats << ln
		}
		stats << tnode(repeat_str('·', rule_w), st.theme.dim_fg)
		// One atomic group per period; packing follows the real
		// pane width so full official nominals never clip, and
		// continuation lines indent to the label width.
		mut sma_groups := [][]vtui.Span{}
		for p in st.prof.sma_periods {
			if v := sma_last(closes, p) {
				arrow := if last.close >= v { '↑' } else { '↓' }
				acol := if last.close >= v { st.up_color } else { st.down_color }
				sma_groups << [sp('${p} ${cur_fmt(st.sym.quote, v)} ', st.theme.fg), sp(arrow, acol)]
			} else {
				sma_groups << [sp('${p} n/a', st.theme.dim_fg)]
			}
		}
		for ln in pack_span_groups([spb('SMA ', st.theme.accent)], sma_groups, avail_w, '    ', '   ', st.theme.fg) {
			stats << ln
		}
		trend_col := if trend == 'Bullish' {
			st.up_color
		} else if trend == 'Bearish' {
			st.down_color
		} else {
			st.theme.dim_fg
		}
		mut ema_groups := [][]vtui.Span{}
		ema_groups << [sp('${st.prof.ema_fast} ${cur_fmt(st.sym.quote, ema_fast)}', st.theme.fg)]
		ema_groups << [sp('${st.prof.ema_slow} ${cur_fmt(st.sym.quote, ema_slow)}', st.theme.fg)]
		ema_groups << [sp('tren ', st.theme.fg), sp(trend, trend_col)]
		for ln in pack_span_groups([spb('EMA ', st.theme.accent)], ema_groups, avail_w, '    ', '   ', st.theme.fg) {
			stats << ln
		}
		if kind.len > 0 {
			when := if ago == 0 { 'candle terakhir' } else { '${ago} candle lalu' }
			side_word := if side == 'above' { 'atas' } else { 'bawah' }
			ccol2 := if kind == 'death' { st.down_color } else { st.up_color }
			for ln in wrap_text_lines('Cross ${kind} · ${when} · harga di ${side_word} EMA${st.prof.ema_fast}', ccol2, false, avail_w) {
				stats << ln
			}
		} else {
			for ln in wrap_text_lines('Cross — (tidak ada cross fresh)', st.theme.dim_fg, false, avail_w) {
				stats << ln
			}
		}
		mut ohlcv_groups := [][]vtui.Span{}
		ohlcv_groups << [sp('O ', st.theme.dim_fg), sp(cur_fmt(st.sym.quote, last.open), st.theme.fg)]
		ohlcv_groups << [sp('H ', st.theme.dim_fg), sp(cur_fmt(st.sym.quote, last.high), st.theme.fg)]
		ohlcv_groups << [sp('L ', st.theme.dim_fg), sp(cur_fmt(st.sym.quote, last.low), st.theme.fg)]
		ohlcv_groups << [sp('Vol ', st.theme.dim_fg), sp(fmt_full(last.volume), st.theme.fg)]
		for ln in pack_span_groups([]vtui.Span{}, ohlcv_groups, avail_w, '', '  ', st.theme.fg) {
			stats << ln
		}
		stats << tnode(repeat_str('·', rule_w), st.theme.dim_fg)
		mut sr_head := 'S&R mingguan · ${st.prof.sr_weeks} minggu · tol ${st.prof.sr_tol_pct:.1f}%'
		if st.prof.sr_cluster_pct > 0 {
			sr_head += ' · cluster ${st.prof.sr_cluster_pct:.1f}%'
		}
		for ln in wrap_text_lines(sr_head, st.theme.accent, true, avail_w) {
			stats << ln
		}
		if st.sr_lines.len > 0 {
			for i, line in st.sr_lines {
				if i == st.sr_price_idx {
					mut pn := tnode(line, st.theme.accent)
					pn.bold = true
					pn.bg = st.bg_side
					pn.paint_bg = true
					stats << pn
					continue
				}
				mut dcol := st.theme.fg
				if i < st.sr_dists.len {
					dcol = if st.sr_dists[i] >= 0 { st.up_color } else { st.down_color }
				}
				stats << tnode(line, dcol)
			}
		} else {
			stats << tnode('  n/a (butuh >=10 minggu)', st.theme.dim_fg)
		}
		stats << tnode(repeat_str('·', rule_w), st.theme.dim_fg)
		for ln in wrap_text_lines('Seasonality · ${st.prof.season_years} tahun · ${st.season_months} bulan', st.theme.accent, true, avail_w) {
			stats << ln
		}
		if st.season_lines.len > 0 {
			for i, line in st.season_lines {
				mut scol := st.theme.fg
				mut bar_n := 0
				if i < st.season_means.len {
					scol = if st.season_means[i] >= 0 { st.up_color } else { st.down_color }
					if st.season_max_abs > 0 {
						abs_mean := if st.season_means[i] < 0 { -st.season_means[i] } else { st.season_means[i] }
						bar_n = int(abs_mean / st.season_max_abs * 8.0)
					}
				}
				if bar_n > 0 {
					stats << vtui.span_node([sp(line, scol), sp('  ${repeat_str('█', bar_n)}', scol)])
				} else {
					stats << tnode(line, scol)
				}
			}
		} else {
			stats << tnode('  n/a (butuh >=365 candle)', st.theme.dim_fg)
		}
		for b in st.season_bullets {
			for ln in wrap_text_lines('· ${b}', st.theme.fg, false, avail_w) {
				stats << ln
			}
		}
	}
	cw, chh, show_side := chart_dims(st.term_w, st.term_h)
	mut ema_fast_s := []f64{}
	mut ema_slow_s := []f64{}
	if st.ema_key == ema_cache_key(st) && st.ema_key.len > 0 {
		ema_fast_s = st.ema_fast_s
		ema_slow_s = st.ema_slow_s
	} else {
		ema_fast_s = last_n(ema_series(closes, st.prof.ema_fast), st.chart_days)
		ema_slow_s = last_n(ema_series(closes, st.prof.ema_slow), st.chart_days)
	}
	series := [
		vtui.ChartSeries{
			label:  'close'
			values: window
			dots:   true
			fg:     st.theme.accent
			has_fg: true
		},
		vtui.ChartSeries{
			label:  'EMA${st.prof.ema_fast}'
			values: ema_fast_s
			fg:     st.up_color
			has_fg: true
		},
		vtui.ChartSeries{
			label:  'EMA${st.prof.ema_slow}'
			values: ema_slow_s
			fg:     st.warn_color
			has_fg: true
		},
	]
	chart_node := vtui.chart_multi_node_t(series, cw, chh, st.theme)
	spark_node := vtui.sparkline_node_t(window, cw, st.theme)
	// Chart panel: subtle lighter box grouping price + volume.
	chart_panel := vtui.box(vtui.Layout{
		direction: .column
		padding:   1
		gap:       1
	}, bg_side, [chart_node, spark_node])
	// Report-lines viewport: everything below the chart scrolls
	// (j/k), the chart itself stays fixed (oracle report pane).
	viewport := main_viewport_rows(st)
	mut max_scroll := 0
	if stats.len > viewport {
		max_scroll = stats.len - viewport
	}
	mut scroll := st.main_scroll
	if scroll > max_scroll {
		scroll = max_scroll
	}
	if scroll < 0 {
		scroll = 0
	}
	mut visible_stats := []vtui.Node{}
	for i in scroll .. stats.len {
		if visible_stats.len >= viewport {
			break
		}
		visible_stats << stats[i]
	}
	main_col := vtui.container_node(vtui.Layout{
		direction: .column
		grow:      1
		shrink:    1
		padding:   1
		gap:       1
	}, [
		chart_panel,
		vtui.container_node(vtui.Layout{ direction: .column }, visible_stats),
	])

	// Sidebar sections (oracle sidebarContent order, slim):
	// open tabs with sparklines, cache status, action log,
	// sysinfo. Report features (S&R, seasonality, steady) live in
	// the main pane, not stacked here. Budget trimming drops
	// lines lowest-priority first (LOG > CACHE > SYSINFO; tabs
	// never drop) so the footer stays on screen when short.
	side_w := side_width(st.term_w)
	inner_w := side_w - 2
	mut sec_headers := []string{}
	mut sec_rows := [][]vtui.Node{}
	mut sec_drop := []int{}
	// TAB section (never dropped).
	mut sym_rows := []vtui.Node{}
	for entry in st.symbols {
		s2 := parse_symbol_for(st.sym.market, entry) or { Symbol{} }
		label := if s2.native.len > 0 { s2.display() } else { entry }
		active := s2.native.len > 0 && s2.native == st.sym.native
		mark := if active { '▸ ' } else { '  ' }
		plain := '${mark}${label}'
		mut fg := st.theme.dim_fg
		if active {
			fg = st.theme.accent
		}
		mut row := vtui.text_node(plain)
		row.fg = fg
		row.bold = active
		if active {
			row.bg = st.bg_root
			row.paint_bg = true
		}
		if s2.native in st.spark_vals {
			vals := st.spark_vals[s2.native]
			spark_w := inner_w - plain.len - 1
			spark := spark_str(vals, spark_w)
			if spark.len > 0 {
				scol := if vals[vals.len - 1] >= vals[0] { st.up_color } else { st.down_color }
				row.text = '${plain} ${spark}'
				row.spans = [
					vtui.Span{ text: plain, fg: fg, has_fg: true, bold: active },
					vtui.Span{ text: ' ' },
					vtui.Span{ text: spark, fg: scol, has_fg: true },
				]
			}
		}
		sym_rows << row
	}
	sec_headers << 'TAB · ${st.sym.market.to_upper()}'
	sec_rows << sym_rows
	sec_drop << -1
	// CACHE section.
	mut cache_rows := []vtui.Node{}
	if st.task_native == st.sym.native && st.task != none {
		cache_rows << tnode('status memuat…', st.theme.fg)
	} else if st.candles.len == 0 {
		cache_rows << tnode('status —', st.theme.fg)
	} else {
		mut src := st.source
		if src.len == 0 {
			src = 'cache'
		}
		cache_rows << tnode('sumber ${src}', st.theme.fg)
		cache_rows << tnode('umur ${cache_age_str(st.sym.native)}', st.theme.fg)
		adj := if st.sym.market == 'crypto' { 'no' } else { 'yes' }
		cache_rows << tnode('adjusted ${adj}', st.theme.fg)
		if cache_is_stale(st) {
			cache_rows << tnode('status stale ⚠', st.warn_color)
		}
	}
	sec_headers << 'CACHE'
	sec_rows << cache_rows
	sec_drop << 1
	// LOG section.
	if st.log.len > 0 {
		mut rows := []vtui.Node{}
		for line in st.log {
			rows << tnode('· ${line}', st.theme.fg)
		}
		sec_headers << 'LOG'
		sec_rows << rows
		sec_drop << 6
	}
	// SYSINFO section (pinned last, dropped only as last resort).
	mut sys_rows := []vtui.Node{}
	for line in sysinfo_lines() {
		sys_rows << tnode(line, st.theme.fg)
	}
	sys_rows << tnode('v0.1.0', st.theme.dim_fg)
	sys_rows << tnode('AKa Project™', st.theme.dim_fg)
	sec_headers << 'SYSINFO'
	sec_rows << sys_rows
	sec_drop << 0
	// Budget trim: terminal rows minus bars and paddings.
	avail := st.term_h - bar_h * 2 - 4
	mut total := 0
	for i in 0 .. sec_rows.len {
		total += 1 + sec_rows[i].len
	}
	// Reserve one blank separator row between emitted sections.
	mut present := 0
	for i in 0 .. sec_rows.len {
		if sec_rows[i].len > 0 {
			present++
		}
	}
	if present > 1 {
		total += present - 1
	}
	for total > avail {
		mut best := -1
		mut best_drop := -2
		for i in 0 .. sec_rows.len {
			if sec_rows[i].len > 0 && sec_drop[i] > best_drop {
				best = i
				best_drop = sec_drop[i]
			}
		}
		if best < 0 || best_drop < 0 {
			break
		}
		mut tmp := sec_rows[best]
		tmp.delete(tmp.len - 1)
		sec_rows[best] = tmp
		total--
		if tmp.len == 0 {
			total--
			sec_headers[best] = ''
		}
	}
	mut side_rows := []vtui.Node{}
	mut first_sec := true
	for i in 0 .. sec_rows.len {
		if sec_rows[i].len == 0 {
			continue
		}
		if !first_sec {
			side_rows << vtui.text_node('')
		}
		first_sec = false
		if sec_headers[i].len > 0 {
			mut h := vtui.text_node(sec_headers[i])
			h.fg = st.theme.accent
			h.bold = true
			side_rows << h
		}
		for r in sec_rows[i] {
			side_rows << r
		}
	}
	sidebar := vtui.box(vtui.Layout{
		direction: .column
		width:     side_w
		padding:   1
		gap:       0
		align:     .stretch
	}, bg_side, side_rows)

	mut body_children := [main_col]
	if show_side && st.sidebar_on {
		body_children << sidebar
	}
	body := vtui.container_node(vtui.Layout{
		direction: .row
		grow:      1
		padding:   1
		gap:       1
	}, body_children)

	mut note := '${profile_label_of(st.sym.market)} · adjusted ${if st.sym.market == 'crypto' { 'no' } else { 'yes' }}'
	if st.palette.is_open() {
		note = 'PALETTE'
	} else if st.help_open {
		note = 'HELP'
	} else if st.leader {
		note = 'LEADER'
	}
	hints := (if st.term_w < 72 {
		['Ctrl+P', '? help', 'Tab tab', 's sidebar', 'Q quit']
	} else {
		['Ctrl+P palette', '? help', 'Tab tab', 's sidebar', 'Q quit']
	}).join(' · ')
	mut footer_text := hints
	if st.term_w - note.len - hints.len - 4 >= 2 {
		footer_text = ' ${note}${get_spaces(st.term_w - note.len - hints.len - 4)}${hints} '
	}
	footer := vtui.box(vtui.Layout{
		direction: .row
		height:    bar_h
		padding:   bar_pad
	}, bg_root, [tnode(footer_text, st.theme.dim_fg)])

	mut palette := vtui.command_palette_node_t(st.palette, st.theme)
	// When open, explicit width + solid bg so the palette paints a
	// panel instead of letting chart text bleed through beside the
	// items. When closed it must paint nothing at all.
	if st.palette.is_open() {
		palette.layout.width = if st.term_w >= 56 { 40 } else { st.term_w - 16 }
		palette.bg = bg_root
		palette.paint_bg = true
	}
	palette.layout.absolute = true
	palette.layout.offset_x = if st.term_w >= 80 { 24 } else { 8 }
	palette.layout.offset_y = if st.term_h >= 32 { 9 } else if st.term_h >= 29 { 5 } else { 1 }
	mut toast_w := 46
	if st.term_w < 80 {
		toast_w = st.term_w - 16
		if toast_w < 20 {
			toast_w = 20
		}
	}
	mut toast := vtui.toast_node_t(st.toast, toast_w, st.theme)
	toast.layout.absolute = true
	toast.layout.offset_x = if st.term_w >= 80 { 30 } else { 6 }
	toast.layout.offset_y = if st.term_h <= 28 { 1 } else { 2 }

	mut root_children := [header, body, footer, palette, toast]
	if st.help_open {
		root_children << help_overlay_node(st)
	}
	return vtui.box(vtui.Layout{
		direction: .column
		align:     .stretch
	}, bg_root, root_children)
}

// vtui-free alias kept local so build_tree reads naturally.
fn vtui_ema_last_two(closes []f64, period int) (f64, f64) {
	return ema_last_two(closes, period)
}

// start_refresh loads candles for the current symbol. With
// force=false a fresh disk-cache hit applies synchronously (no
// blank loading state, no network); otherwise a background task
// fetches (cache-first unless forced) and lands via tui_tick.
fn start_refresh(mut st TuiState, force bool) {
	native := st.sym.native
	if !force {
		path := cache_file_path(native)
		if cached := load_cache_fresh(path, st.prof.cache_ttl_min) {
			if cached.len >= 30 {
				st.candles = cached
				store_mem(mut st, native, cached)
				st.source = 'cache disk'
				st.task = none
				st.task_native = native
				refresh_stats(mut st)
				st.toast.show('Cache: ${native} (${cached.len} candles)')
				return
			}
		}
	}
	market := st.sym.market
	days := st.days
	prof := st.prof
	st.task_native = native
	st.task = vtui.spawn_task(fn [native, market, days, prof, force] () []Candle {
		sym2 := Symbol{
			market: market
			native: native
		}
		return fetch_candles_mode(sym2, days, prof, !force) or { return []Candle{} }
	})
	st.toast.show('Refreshing ${native}...')
}

fn market_index(m string) int {
	match m {
		'idx' { return 1 }
		'us' { return 2 }
		else { return 0 }
	}
}

fn market_at(idx int) string {
	match idx {
		1 { return 'idx' }
		2 { return 'us' }
		else { return 'crypto' }
	}
}

fn find_symbol_index(symbols []string, market string, native string) int {
	for i, entry in symbols {
		s2 := parse_symbol_for(market, entry) or { continue }
		if s2.native == native {
			return i
		}
	}
	return -1
}

// refresh_stats recomputes the sidebar S&R/seasonality lines from
// the current candles (called whenever new data lands).
fn refresh_stats(mut st TuiState) {
	st.sr_lines = []
	st.season_lines = []
	st.steady_name = ''
	st.steady_win = 0.0
	st.sr_dists = []
	st.sr_price_idx = -1
	st.season_means = []
	st.season_months = 0
	st.season_bullets = []
	st.season_max_abs = 0.0
	refresh_ema_cache(mut st)
	if st.candles.len == 0 {
		return
	}
	last_close := st.candles[st.candles.len - 1].close
	resists, supports, _, sr_ok := sr_block(st.candles, st.prof)
	if sr_ok {
		// Price ladder: all levels sorted by price descending
		// (labels keep per-type numbering by proximity), with
		// the current-price marker inserted at its true
		// position instead of appended at the end.
		mut lv_price := []f64{}
		mut lv_count := []int{}
		mut lv_label := []string{}
		mut lv_dist := []f64{}
		for i, r in resists {
			lv_price << r.price
			lv_count << r.count
			lv_label << 'R${i + 1}'
			lv_dist << if last_close > 0 { (r.price - last_close) / last_close * 100 } else { 0.0 }
		}
		for i, s in supports {
			lv_price << s.price
			lv_count << s.count
			lv_label << 'S${i + 1}'
			lv_dist << if last_close > 0 { (s.price - last_close) / last_close * 100 } else { 0.0 }
		}
		mut order := []int{}
		for i in 0 .. lv_price.len {
			order << i
		}
		for i in 1 .. order.len {
			mut j := i
			for j > 0 && lv_price[order[j - 1]] < lv_price[order[j]] {
				tmp := order[j - 1]
				order[j - 1] = order[j]
				order[j] = tmp
				j--
			}
		}
		mut price_inserted := false
		for oi in order {
			if !price_inserted && last_close > 0 && lv_price[oi] <= last_close {
				st.sr_price_idx = st.sr_lines.len
				st.sr_lines << '▸ harga ${cur_fmt(st.sym.quote, last_close)}'
				st.sr_dists << 0.0
				price_inserted = true
			}
			mut line := '${lv_label[oi]} ${cur_fmt(st.sym.quote, lv_price[oi])}'
			if last_close > 0 {
				line += ' (${signed1(lv_dist[oi])}%)'
			}
			line += ' ${lv_count[oi]}x'
			st.sr_lines << line
			st.sr_dists << lv_dist[oi]
		}
		if !price_inserted && last_close > 0 {
			st.sr_price_idx = st.sr_lines.len
			st.sr_lines << '▸ harga ${cur_fmt(st.sym.quote, last_close)}'
			st.sr_dists << 0.0
		}
	}
	rows, _, season_ok := seasonality(st.candles, st.prof.season_years)
	if season_ok {
		// Steady month = highest win rate (oracle Insight).
		mut best_win := -1.0
		for r in rows {
			if r.win_pct > best_win {
				best_win = r.win_pct
				st.steady_name = r.name
				st.steady_win = r.win_pct
			}
		}
		st.season_months = rows.len
		if rows.len > 0 {
			best := rows[0]
			st.season_bullets << 'Paling cuan (mean): ${best.name} (${signed1(best.mean_pct)}%)'
			if rows.len > 1 {
				worst := rows[rows.len - 1]
				st.season_bullets << 'Paling rugi (mean): ${worst.name} (${signed1(worst.mean_pct)}%)'
			}
			if st.steady_win > 0 && st.steady_name.len > 0 {
				st.season_bullets << 'Paling konsisten (winrate): ${st.steady_name} (${st.steady_win:.0f}%)'
			}
		}
		for ri in 0 .. rows.len {
			r := rows[ri]
			st.season_lines << '${r.name} ${signed1(r.mean_pct)}% win ${r.win_pct:.0f}%'
			st.season_means << r.mean_pct
			abs_mean := if r.mean_pct < 0 { -r.mean_pct } else { r.mean_pct }
			if abs_mean > st.season_max_abs {
				st.season_max_abs = abs_mean
			}
		}
	}
}

fn load_symbol(mut st TuiState, sym2 Symbol, prof2 Profile) {
	old_market := st.sym.market
	st.sym = sym2
	st.prof = prof2
	// Each market keeps its own open-tab list for the session
	// (oracle profileSymbols); seeded from config on first visit.
	if old_market != sym2.market {
		if sym2.market !in st.symbols_by_market {
			st.symbols_by_market[sym2.market] = prof2.symbols.clone()
		}
		st.symbols = st.symbols_by_market[sym2.market]
	}
	if sym2.native in st.mem {
		cached := st.mem[sym2.native]
		if cached.len > 0 {
			st.candles = cached
			st.source = 'cache sesi'
			refresh_stats(mut st)
			st.toast.show('Cache: ${sym2.native} (${cached.len} candles)')
			return
		}
	}
	st.candles = []
	st.sr_lines = []
	st.season_lines = []
	st.steady_name = ''
	st.steady_win = 0.0
	st.sr_price_idx = -1
	start_refresh(mut st, false)
}

fn cycle_symbol(mut st TuiState, dir int) {
	if st.symbols.len == 0 {
		return
	}
	cur := find_symbol_index(st.symbols, st.sym.market, st.sym.native)
	mut next := cur + dir
	if next < 0 {
		next = st.symbols.len - 1
	}
	if next >= st.symbols.len {
		next = 0
	}
	if next == cur {
		return
	}
	sym2 := parse_symbol_for(st.sym.market, st.symbols[next]) or { return }
	load_symbol(mut st, sym2, st.prof)
}

fn switch_market(mut st TuiState) {
	m := market_at(st.tabs.selected)
	if m != st.sym.market {
		switch_to_market(mut st, m)
	}
}

// switch_to_market moves to another profile (oracle
// switchProfile): remembers the active tab of the old profile and
// returns to the remembered tab of the new one (already-loaded
// tabs show instantly from the session cache).
fn switch_to_market(mut st TuiState, m string) {
	st.tabs.set_selected(market_index(m))
	if st.sym.market == m {
		st.toast.show('profil ${profile_label_of(m)} sudah aktif')
		return
	}
	st.last_native[st.sym.market] = st.sym.native
	prof2 := profile_from_config(st.cfg, m)
	if m !in st.symbols_by_market {
		st.symbols_by_market[m] = prof2.symbols.clone()
	}
	st.symbols = st.symbols_by_market[m]
	if st.symbols.len == 0 {
		return
	}
	mut entry := st.symbols[0]
	if want := st.last_native[m] {
		for e in st.symbols {
			s2 := parse_symbol_for(m, e) or { continue }
			if s2.native == want {
				entry = e
				break
			}
		}
	}
	sym2 := parse_symbol_for(m, entry) or { return }
	load_symbol(mut st, sym2, prof2)
	add_log(mut st, 'profil ${profile_label_of(m)}')
	jalur := if m == 'idx' { 'Yahoo IDX' } else if m == 'us' { 'Yahoo universal' } else { 'Indodax' }
	st.toast.show('profil ${profile_label_of(m)} · jalur ${jalur}')
}

// palette_commands builds the command list for the active palette
// mode. Main mirrors the oracle palette items (Indonesian labels);
// symbol/theme/days are sub-lists opened from main commands.
fn palette_commands(st &TuiState) []string {
	if st.palette_mode == 'symbol' {
		return symbol_mode_commands(st)
	}
	if st.palette_mode == 'theme' {
		return theme_mode_commands(st)
	}
	if st.palette_mode == 'days' {
		return ['Days: 30', 'Days: 90', 'Days: 180', 'Days: 365']
	}
	return [
		'Buka simbol…', 'Tutup tab', 'Tab berikutnya', 'Tab sebelumnya',
		'Profil Crypto (Indodax)', 'Profil IDX (Yahoo)', 'Profil US/Yahoo universal',
		'Profil berikutnya', 'Refresh laporan', 'Toggle sidebar', 'Lihat cache',
		'Ekspor JSON', 'Ekspor CSV', 'Chart days…', 'Ganti tema',
		'Supported (Traktir Kopi)', 'Bantuan', 'Keluar',
	]
}

// symbol_mode_commands lists open tabs of the active profile
// first, then the catalog (ticker · name · keywords) so typing a
// name or alias finds the ticker (oracle showPrompt order).
fn symbol_mode_commands(st &TuiState) []string {
	mut cmds := []string{}
	mut seen := map[string]bool{}
	for entry in st.symbols {
		s2 := parse_symbol_for(st.sym.market, entry) or { continue }
		seen[s2.native.to_upper()] = true
		mut label := s2.display()
		mut name := suggestion_name(st.sym.market, label)
		if name.len == 0 {
			name = suggestion_name(st.sym.market, s2.native)
		}
		if name.len > 0 && name.to_upper() != label.to_upper() {
			label = '${label} · ${name}'
		}
		cmds << label
	}
	for s in symbol_catalog(st.sym.market) {
		p := parse_symbol_for(st.sym.market, s.ticker) or { continue }
		if p.native.to_upper() in seen {
			continue
		}
		seen[p.native.to_upper()] = true
		cmds << '${s.ticker} · ${s.name} · ${s.keywords}'
	}
	return cmds
}

fn theme_mode_commands(st &TuiState) []string {
	mut cmds := []string{}
	for s in theme_specs() {
		mut label := 'Theme: ${s.label}'
		if s.name == st.theme_name {
			label += ' ✓'
		}
		cmds << label
	}
	return cmds
}

fn open_palette(mut st TuiState) {
	st.palette_mode = 'main'
	st.palette.commands = palette_commands(&st)
	st.palette.open()
}

fn open_symbol_mode(mut st TuiState) {
	st.palette_mode = 'symbol'
	st.palette.commands = symbol_mode_commands(&st)
	st.palette.open()
}

fn open_days_mode(mut st TuiState) {
	st.palette_mode = 'days'
	st.palette.commands = palette_commands(&st)
	st.palette.open()
}

fn open_theme_mode(mut st TuiState) {
	st.palette_mode = 'theme'
	st.theme_before = st.theme_name
	st.palette.commands = theme_mode_commands(&st)
	st.palette.open()
	for i, c in st.palette.commands {
		if c.starts_with('Theme: ') {
			lbl := c['Theme: '.len..].replace(' ✓', '').trim_space()
			if theme_name_by_label(lbl) == st.theme_name {
				st.palette.highlight = i
				break
			}
		}
	}
	preview_theme_from_palette(mut st)
}

// preview_theme_from_palette applies the highlighted theme live
// (oracle theme picker preview); Enter persists, Esc restores.
fn preview_theme_from_palette(mut st TuiState) {
	if st.palette_mode != 'theme' {
		return
	}
	cmd := st.palette.selected() or { return }
	if cmd.starts_with('Theme: ') {
		lbl := cmd['Theme: '.len..].replace(' ✓', '').trim_space()
		apply_theme_name(mut st, theme_name_by_label(lbl))
	}
}

// open_symbol_input parses free-form input as a symbol in the
// current market and opens its tab (oracle openSymbolBare): an
// already-open tab is just activated, a new one is appended to
// the profile list and persisted to config.json.
fn open_symbol_input(mut st TuiState, raw string) {
	sym := parse_symbol_for(st.sym.market, raw) or {
		st.toast.show('Unknown symbol: ${raw}')
		return
	}
	if sym.market != st.sym.market {
		num := match sym.market {
			'idx' { '2' }
			'us' { '3' }
			else { '1' }
		}
		st.toast.show('simbol ${sym.display()} bukan profil ${profile_label_of(st.sym.market)} — pindah ke profil ${profile_label_of(sym.market)} dulu (tombol ${num} / ctrl+x p)')
		return
	}
	if find_symbol_index(st.symbols, st.sym.market, sym.native) >= 0 {
		load_symbol(mut st, sym, st.prof)
		st.toast.show('tab ${sym.display()} sudah terbuka')
		return
	}
	entry := sym.display()
	st.symbols << entry
	st.symbols_by_market[st.sym.market] = st.symbols
	load_symbol(mut st, sym, st.prof)
	add_log(mut st, 'buka ${entry}')
	if st.cfg_path.len > 0 {
		if !merge_symbols_cfg(st.cfg_path, sym.market, [entry]) {
			add_log(mut st, 'simbol tidak disimpan: ${entry}')
		}
	}
}

// close_tab removes the active tab (oracle closeTab): the last
// tab of a profile cannot be closed; the tab at the same
// position (or the new last one) becomes active.
fn close_tab(mut st TuiState) {
	idx := find_symbol_index(st.symbols, st.sym.market, st.sym.native)
	if idx < 0 {
		return
	}
	if st.symbols.len <= 1 {
		st.toast.show('tab terakhir di profil ${profile_label_of(st.sym.market)} tidak bisa ditutup')
		return
	}
	removed := st.symbols[idx]
	st.symbols.delete(idx)
	st.symbols_by_market[st.sym.market] = st.symbols
	mut next_idx := idx
	if next_idx >= st.symbols.len {
		next_idx = st.symbols.len - 1
	}
	s2 := parse_symbol_for(st.sym.market, st.symbols[next_idx]) or { return }
	load_symbol(mut st, s2, st.prof)
	add_log(mut st, 'tutup ${removed}')
	if st.cfg_path.len > 0 {
		if !remove_symbol_cfg(st.cfg_path, st.sym.market, removed) {
			add_log(mut st, 'simbol tidak dihapus dari config: ${removed}')
		}
	}
	st.toast.show('tab ${removed} ditutup')
}

fn open_saweria(mut st TuiState) {
	url := 'https://saweria.co/AKaAturDompet'
	r1 := os.exec(['termux-open-url', url])
	mut opened := r1.exit_code == 0
	if !opened {
		r2 := os.exec(['xdg-open', url])
		opened = r2.exit_code == 0
	}
	if opened {
		add_log(mut st, 'saweria')
		st.toast.show('membuka Saweria di browser')
		return
	}
	st.toast.show(url)
}

// run_mode_action executes a chosen palette entry in the active
// mode, then resets to main mode — unless the action itself
// opened a sub-mode (symbol/theme/days), which must stay active.
fn run_mode_action(mut st TuiState, cmd string) {
	before := st.palette_mode
	match st.palette_mode {
		'symbol' {
			ticker := cmd.split(' · ')[0].trim_space()
			open_symbol_input(mut st, ticker)
		}
		'theme' {
			label := cmd['Theme: '.len..].replace(' ✓', '').trim_space()
			name := theme_name_by_label(label)
			apply_theme_name(mut st, name)
			if st.cfg_path.len > 0 {
				if !save_theme_cfg(st.cfg_path, name) {
					add_log(mut st, 'tema tidak disimpan: ${name}')
				}
			}
			add_log(mut st, 'tema: ${label}')
			st.toast.show('tema: ${label}')
		}
		'days' {
			n := cmd['Days: '.len..].split(' ')[0].int()
			set_chart_days(mut st, n)
		}
		else {
			run_main_action(mut st, cmd)
		}
	}
	if st.palette_mode == before {
		st.palette_mode = 'main'
	}
}

// run_main_action mirrors the oracle runCommand dispatch.
fn run_main_action(mut st TuiState, cmd string) {
	match cmd {
		'Buka simbol…' { open_symbol_mode(mut st) }
		'Tutup tab' { close_tab(mut st) }
		'Tab berikutnya' { cycle_symbol(mut st, 1) }
		'Tab sebelumnya' { cycle_symbol(mut st, -1) }
		'Profil Crypto (Indodax)' { switch_to_market(mut st, 'crypto') }
		'Profil IDX (Yahoo)' { switch_to_market(mut st, 'idx') }
		'Profil US/Yahoo universal' { switch_to_market(mut st, 'us') }
		'Profil berikutnya' { switch_to_market(mut st, next_profile_market(st.sym.market)) }
		'Refresh laporan' {
			add_log(mut st, 'refresh ${st.sym.native}')
			start_refresh(mut st, true)
		}
		'Toggle sidebar' {
			st.sidebar_on = !st.sidebar_on
			on_off := if st.sidebar_on { 'on' } else { 'off' }
			add_log(mut st, 'sidebar ${on_off}')
		}
		'Lihat cache' { st.toast.show(cache_info_text(&st)) }
		'Ekspor JSON' { export_candles(mut st, false) }
		'Ekspor CSV' { export_candles(mut st, true) }
		'Chart days…' { open_days_mode(mut st) }
		'Ganti tema' { open_theme_mode(mut st) }
		'Supported (Traktir Kopi)' { open_saweria(mut st) }
		'Bantuan' {
			st.help_open = true
			st.help_scroll = 0
		}
		'Keluar' { exit(0) }
		else {}
	}
}

fn tui_tick(mut st TuiState, elapsed i64) bool {
	mut dirty := false
	if st.leader && elapsed - st.leader_ms > 3000 {
		st.leader = false
		dirty = true
	}
	if task := st.task {
		if task.is_done() {
			if res := task.poll() {
				if res.len > 0 {
					store_mem(mut st, st.task_native, res)
					if st.task_native == st.sym.native {
						st.candles = res
						st.source = if st.sym.market == 'crypto' { 'Indodax' } else { 'Yahoo' }
						refresh_stats(mut st)
						st.toast.show('Data refreshed (${res.len} candles)')
					}
				}
			}
			st.task = none
			dirty = true
		}
	}
	if elapsed - st.last_ms < 100 {
		return dirty
	}
	st.last_ms = elapsed
	if st.toast.visible() {
		st.toast.advance()
		dirty = true
	}
	return dirty
}

// help_overlay_node builds the centered help panel (oracle
// helpView): title with scroll position plus the visible window
// of help lines, painted solid over the UI.
fn help_overlay_node(st &TuiState) vtui.Node {
	mut w := st.term_w - 8
	if w > 68 {
		w = 68
	}
	if w < 24 {
		w = 24
	}
	lines := help_lines()
	rows := help_max_rows(st)
	start := if st.help_scroll > help_max_scroll(st) { help_max_scroll(st) } else { st.help_scroll }
	mut end := start + rows
	if end > lines.len {
		end = lines.len
	}
	maxs := help_max_scroll(st)
	title := if maxs > 0 { 'bantuan · ${start + 1}–${end}/${lines.len}' } else { 'bantuan' }
	mut nodes := []vtui.Node{}
	mut th := tnode(title, st.theme.accent)
	th.bold = true
	nodes << th
	for i in start .. end {
		nodes << tnode(lines[i], st.theme.fg)
	}
	mut b := vtui.box(vtui.Layout{
		direction: .column
		width:     w
		padding:   1
	}, st.bg_root, nodes)
	b.layout.absolute = true
	b.layout.offset_x = (st.term_w - w) / 2
	if b.layout.offset_x < 0 {
		b.layout.offset_x = 0
	}
	b.layout.offset_y = 1
	b.bg = st.bg_root
	b.paint_bg = true
	return b
}

// help_lines is the static help overlay content (mirrors the
// oracle help groups, with VOCaS bindings where they differ).
fn help_lines() []string {
	return [
		'Navigasi',
		'  ctrl+p        command palette',
		'  ?             tampilkan / tutup bantuan',
		'  tab / ]       tab berikutnya (profil aktif)',
		'  shift+tab / [ tab sebelumnya',
		'  1 / 2 / 3     profil Crypto / IDX / US',
		'  j / k         scroll laporan',
		'  s             toggle sidebar',
		'  n / b         siklus tab (alias)',
		'  esc           tutup overlay',
		'  ctrl+c / q    keluar',
		'',
		'Leader (ctrl+x)',
		'  n             buka simbol (tab baru)',
		'  w             tutup tab aktif',
		'  p             profil berikutnya',
		'  b             toggle sidebar',
		'  r             refresh laporan',
		'  c             lihat status cache',
		'  e             ekspor JSON',
		'  q             keluar',
		'',
		'Tampilan',
		'  ctrl+p → tema      preview langsung, esc batal',
		'  ctrl+p → chart days jumlah candle grafik (10–365)',
		'  ctrl+p → supported buka Saweria di browser',
		'  config theme       tema awal dari config.json',
		'',
		'v0.1.0 · data Indodax/Yahoo',
		'j/k scroll · esc tutup',
	]
}

fn help_max_rows(st &TuiState) int {
	rows := st.term_h - 2
	return if rows < 1 { 1 } else { rows }
}

fn help_max_scroll(st &TuiState) int {
	ms := help_lines().len - help_max_rows(st)
	return if ms < 0 { 0 } else { ms }
}

// main_viewport_rows is how many report lines fit in the main
// pane below chart/sparkline at the current terminal size.
fn main_viewport_rows(st &TuiState) int {
	_, chh, _ := chart_dims(st.term_w, st.term_h)
	// Body inner minus main padding (2) + chart panel (padding 2
	// + chart block chh+1 + gap + sparkline) + gap = chh + 8.
	vp := (st.term_h - 2 - 2) - (chh + 8)
	return if vp < 1 { 1 } else { vp }
}

fn help_page_size(st &TuiState) int {
	p := help_max_rows(st) - 1
	return if p < 1 { 1 } else { p }
}

fn help_key(mut st TuiState, e &tui.Event) bool {
	maxs := help_max_scroll(&st)
	page := help_page_size(&st)
	u := e.utf8
	if u == 'j' || e.code == .down {
		st.help_scroll += 1
	} else if u == 'k' || e.code == .up {
		st.help_scroll -= 1
	} else if u == 'g' || e.code == .home {
		st.help_scroll = 0
	} else if u == 'G' || e.code == .end {
		st.help_scroll = maxs
	} else if e.code == .f && e.modifiers.has(.ctrl) {
		st.help_scroll += page
	} else if e.code == .b && e.modifiers.has(.ctrl) {
		st.help_scroll -= page
	} else if e.code == .escape || e.code == .enter || u == 'q' || u == '?' || u == ' ' {
		st.help_open = false
		st.help_scroll = 0
	}
	if st.help_scroll < 0 {
		st.help_scroll = 0
	}
	if st.help_scroll > maxs {
		st.help_scroll = maxs
	}
	return true
}

fn tui_key(mut st TuiState, e &tui.Event) bool {
	if st.help_open {
		return help_key(mut st, e)
	}
	if st.palette.is_open() {
		handled := st.palette.handle_key(e.code, e.utf8, e.modifiers.has(.ctrl),
			e.modifiers.has(.alt))
		if !st.palette.is_open() && e.code == .enter {
			cmd := st.palette.selected() or { '' }
			if cmd.len > 0 {
				run_mode_action(mut st, cmd)
			} else {
				// No entry matched the typed text: symbol mode
				// opens the text as a symbol; days mode parses
				// it as a number (oracle prompt behavior).
				q := st.palette.input.text.trim_space()
				if q.len > 0 {
					match st.palette_mode {
						'symbol' { open_symbol_input(mut st, q) }
						'days' {
							n := q.int()
							if n > 0 {
								set_chart_days(mut st, n)
							} else {
								st.toast.show('chart days harus angka 10..365')
							}
						}
						else {}
					}
				}
				st.palette_mode = 'main'
			}
		} else if !st.palette.is_open() && e.code == .escape {
			if st.palette_mode == 'theme' {
				apply_theme_name(mut st, st.theme_before)
			}
			st.palette_mode = 'main'
		} else if st.palette.is_open() && st.palette_mode == 'theme' {
			preview_theme_from_palette(mut st)
		}
		return handled
	}
	// Leader sequences (ctrl+x then key; oracle keymap defaults).
	if st.leader {
		st.leader = false
		match e.utf8 {
			'n' { open_symbol_mode(mut st) }
			'w' { close_tab(mut st) }
			'b' {
				st.sidebar_on = !st.sidebar_on
				on_off := if st.sidebar_on { 'on' } else { 'off' }
				add_log(mut st, 'sidebar ${on_off}')
			}
			'p' { switch_to_market(mut st, next_profile_market(st.sym.market)) }
			'r' {
				add_log(mut st, 'refresh ${st.sym.native}')
				start_refresh(mut st, true)
			}
			'c' { st.toast.show(cache_info_text(&st)) }
			'e' { export_candles(mut st, false) }
			'q' { exit(0) }
			else {}
		}
		return true
	}
	if e.code == .x && e.modifiers.has(.ctrl) {
		st.leader = true
		st.leader_ms = st.last_ms
		return true
	}
	if e.code == .p && e.modifiers.has(.ctrl) {
		open_palette(mut st)
		return true
	}
	if e.utf8 == '?' {
		st.help_open = true
		st.help_scroll = 0
		return true
	}
	if e.code == .tab {
		if e.modifiers.has(.shift) {
			cycle_symbol(mut st, -1)
		} else {
			cycle_symbol(mut st, 1)
		}
		return true
	}
	match e.utf8 {
		'n' {
			cycle_symbol(mut st, 1)
			return true
		}
		'b' {
			cycle_symbol(mut st, -1)
			return true
		}
		']' {
			cycle_symbol(mut st, 1)
			return true
		}
		'[' {
			cycle_symbol(mut st, -1)
			return true
		}
		's' {
			st.sidebar_on = !st.sidebar_on
			return true
		}
		else {}
	}
	if e.code == ._1 {
		switch_to_market(mut st, 'crypto')
		return true
	}
	if e.code == ._2 {
		switch_to_market(mut st, 'idx')
		return true
	}
	if e.code == ._3 {
		switch_to_market(mut st, 'us')
		return true
	}
	// Report-pane scroll (oracle j/k/g/G + page keys).
	u2 := e.utf8
	if u2 == 'j' || e.code == .down {
		st.main_scroll += 1
		return true
	}
	if u2 == 'k' || e.code == .up {
		st.main_scroll -= 1
		return true
	}
	if u2 == 'g' || e.code == .home {
		st.main_scroll = 0
		return true
	}
	if u2 == 'G' || e.code == .end {
		st.main_scroll = 1 << 30
		return true
	}
	if e.code == .f && e.modifiers.has(.ctrl) {
		st.main_scroll += main_viewport_rows(&st)
		return true
	}
	if e.code == .b && e.modifiers.has(.ctrl) {
		st.main_scroll -= main_viewport_rows(&st)
		return true
	}
	before := st.tabs.selected
	if st.tabs.handle_key(e.code) {
		if st.tabs.selected != before {
			switch_market(mut st)
		}
		return true
	}
	return false
}

// run_tui starts the VOCaS terminal UI immediately; candles load
// via start_refresh (session/disk cache hit or network fetch).
pub fn run_tui(sym Symbol, prof Profile, days int, theme_name string, cfg UserConfig, cfg_path string) ! {
	mut tabs0 := vtui.new_tabs_state(['Crypto', 'IDX', 'US'])
	tabs0.set_selected(market_index(sym.market))
	tw, th := term.get_terminal_size()
	built := build_theme(theme_name)
	mut st := &TuiState{
		sym:     sym
		prof:    prof
		days:    days
		cfg:     cfg
		cfg_path: cfg_path
		symbols: prof.symbols.clone()
		symbols_by_market: {
			sym.market: prof.symbols.clone()
		}
		last_native: {}
		mem:         {}
		spark_vals:  {}
		chart_days:  if prof.chart_days > 0 { prof.chart_days } else { 90 }
		term_w:      if tw > 0 { tw } else { 80 }
		term_h:      if th > 0 { th } else { 24 }
		tabs:        tabs0
		palette:     vtui.new_command_palette(['Buka simbol…', 'Keluar'])
		toast:       vtui.new_toast('VOCaS TUI — Ctrl+P perintah · ? bantuan')
		theme_name:  built.name
		theme:       built.theme
		bg_root:     built.bg
		bg_side:     built.side
		up_color:    built.up
		down_color:  built.down
		warn_color:  built.warn
	}
	st.cfg.theme = built.name
	add_log(mut st, 'mulai · ${prof.symbols.len} tab')
	start_refresh(mut st, false)
	mut app := vtui.new_app(fn [st] () vtui.Node { return build_tree(st) })
	app.title = 'VOCaS'
	app.auto_focus = true
	app.focus_ring = true
	app.text_select = true
	app.on_resize = fn [mut st] (w int, h int) {
		st.term_w = w
		st.term_h = h
	}
	app.on_tick = fn [mut st] (elapsed i64, _ i64) bool { return tui_tick(mut st, elapsed) }
	app.on_key = fn [mut st] (e &tui.Event) bool { return tui_key(mut st, e) }
	app.run()!
}
