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
	light   bool
	task    ?&vtui.Task[[]Candle]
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
	mut w := 48
	if term_w < 72 {
		w = 32
	}
	if term_w < 56 {
		w = 24
	}
	h := if term_h <= 24 { 4 } else { 8 }
	return w, h, term_w >= 64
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
		lines << 'RAM ${(total_kb - avail_kb) / 1024} / ${total_kb / 1024} MB'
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

fn build_tree(st &TuiState) vtui.Node {
	closes := st.candles.map(it.close)
	window := last_n(closes, st.prof.chart_days)
	last := if st.candles.len > 0 {
		st.candles[st.candles.len - 1]
	} else {
		Candle{ date: '-', close: 0.0 }
	}
	mut title := vtui.text_node('VOCaS — ${st.sym.display()}')
	title.fg = st.theme.accent_fg
	title.bold = true
	source_id := if st.sym.market == 'crypto' { 'Indodax' } else { 'Yahoo' }
	mut subtitle := vtui.text_node(' ${source_id} · profile ${st.prof.name}')
	subtitle.fg = st.theme.accent_fg
	header := vtui.box(vtui.Layout{
		direction: .row
		height:    3
		padding:   1
		align:     .center
	}, st.theme.accent, [title, subtitle])

	_, ema_fast := vtui_ema_last_two(closes, st.prof.ema_fast)
	_, ema_slow := vtui_ema_last_two(closes, st.prof.ema_slow)
	trend := ema_trend(closes, st.prof.ema_fast, st.prof.ema_slow)
	kind, ago := cross_fresh(closes, st.prof.ema_fast)
	side := if last.close >= ema_fast { 'above' } else { 'below' }
	cross_text := if kind.len > 0 {
		'Cross ${kind} ${ago} bar(s) ago'
	} else {
		'Cross none (5 bars)'
	}
	mut stats := [
		vtui.text_node(if st.candles.len == 0 {
			'Loading ${st.sym.native}…'
		} else {
			'last ${last.date}: ${last.close:.0f} (${side} EMA${st.prof.ema_fast})'
		}),
	]
	mut sma_parts := []string{}
	for p in st.prof.sma_periods {
		if v := sma_last(closes, p) {
			arrow := if last.close >= v { '↑' } else { '↓' }
			sma_parts << 'SMA${p} ${v:.0f} ${arrow}'
		}
	}
	stats << vtui.text_node(if sma_parts.len > 0 { sma_parts.join('   ') } else { 'SMA —' })
	stats << vtui.text_node('EMA${st.prof.ema_fast}: ${ema_fast:.0f}  EMA${st.prof.ema_slow}: ${ema_slow:.0f}  ${trend}')
	stats << vtui.text_node(cross_text)
	cw, chh, show_side := chart_dims(st.term_w, st.term_h)
	ema_fast_s := last_n(ema_series(closes, st.prof.ema_fast), st.prof.chart_days)
	ema_slow_s := last_n(ema_series(closes, st.prof.ema_slow), st.prof.chart_days)
	series := [
		vtui.ChartSeries{
			label:  'close'
			values: window
			dots:   true
		},
		vtui.ChartSeries{
			label:  'EMA${st.prof.ema_fast}'
			values: ema_fast_s
		},
		vtui.ChartSeries{
			label:  'EMA${st.prof.ema_slow}'
			values: ema_slow_s
			fg:     st.theme.dim_fg
			has_fg: true
		},
	]
	main_col := vtui.container_node(vtui.Layout{
		direction: .column
		grow:      1
		padding:   1
		gap:       1
	}, [
		vtui.tabs_node_t(st.tabs, st.theme),
		vtui.chart_multi_node_t(series, cw, chh, st.theme),
		vtui.sparkline_node_t(window, cw, st.theme),
		vtui.container_node(vtui.Layout{ direction: .column }, stats),
	])

	mut side_rows := []vtui.Node{}
	mut sym_title := vtui.text_node('SYMBOLS')
	sym_title.fg = st.theme.dim_fg
	side_rows << sym_title
	for entry in st.symbols {
		s2 := parse_symbol_for(st.sym.market, entry) or { Symbol{} }
		label := if s2.native.len > 0 { s2.display() } else { entry }
		mut row := vtui.text_node('  ${label}')
		if s2.native.len > 0 && s2.native == st.sym.native {
			row.text = '▸ ${label}'
			row.fg = st.theme.accent
			row.bold = true
		} else {
			row.fg = st.theme.dim_fg
		}
		side_rows << row
	}
	mut prof_title := vtui.text_node('PROFILE ${st.prof.name}')
	prof_title.fg = st.theme.dim_fg
	side_rows << prof_title
	side_rows << vtui.text_node('SMA ${st.prof.sma_periods}')
	side_rows << vtui.text_node('EMA ${st.prof.ema_fast}/${st.prof.ema_slow}')
	if st.sr_lines.len > 0 {
		mut sr_title := vtui.text_node('S&R')
		sr_title.fg = st.theme.dim_fg
		side_rows << sr_title
		for line in st.sr_lines {
			side_rows << vtui.text_node(line)
		}
	}
	if st.season_lines.len > 0 {
		mut season_title := vtui.text_node('SEASON top3')
		season_title.fg = st.theme.dim_fg
		side_rows << season_title
		for line in st.season_lines {
			side_rows << vtui.text_node(line)
		}
	}
	mut sys_title := vtui.text_node('SYSINFO')
	sys_title.fg = st.theme.dim_fg
	side_rows << sys_title
	for line in sysinfo_lines() {
		side_rows << vtui.text_node(line)
	}
	sidebar := vtui.box(vtui.Layout{
		direction: .column
		width:     26
		padding:   1
		gap:       0
	}, tui.Color{ r: 40, g: 44, b: 52 }, side_rows)

	mut body_children := [main_col]
	if show_side {
		body_children << sidebar
	}
	body := vtui.container_node(vtui.Layout{
		direction: .row
		grow:      1
		padding:   1
		gap:       1
	}, body_children)

	footer := vtui.box(vtui.Layout{
		direction: .row
		height:    3
		padding:   1
		align:     .center
	}, st.theme.accent, [
		vtui.help_node_t(['Ctrl+P palette', '1/2/3 profile', 'N/B symbol', 'Tab focus', 'Q quit'], st.theme),
	])

	mut palette := vtui.command_palette_node_t(st.palette, st.theme)
	palette.layout.absolute = true
	palette.layout.offset_x = if st.term_w >= 80 { 24 } else { 8 }
	palette.layout.offset_y = if st.term_h >= 28 { 9 } else { 5 }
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
	toast.layout.offset_y = 2

	return vtui.box(vtui.Layout{
		direction: .column
		align:     .stretch
	}, tui.Color{ r: 24, g: 24, b: 30 }, [header, body, footer, palette, toast])
}

// vtui-free alias kept local so build_tree reads naturally.
fn vtui_ema_last_two(closes []f64, period int) (f64, f64) {
	return ema_last_two(closes, period)
}

// start_refresh spawns the background candle fetch (cache-first
// inside fetch_candles); the result lands via tui_tick polling.
fn start_refresh(mut st TuiState, announce bool) {
	native := st.sym.native
	market := st.sym.market
	days := st.days
	prof := st.prof
	st.task = vtui.spawn_task(fn [native, market, days, prof] () []Candle {
		sym2 := Symbol{
			market: market
			native: native
		}
		return fetch_candles(sym2, days, prof) or { return []Candle{} }
	})
	if announce {
		st.toast.show('Refreshing ${native}...')
	}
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
	if st.candles.len == 0 {
		return
	}
	resists, supports, _, sr_ok := sr_block(st.candles, st.prof)
	if sr_ok {
		for i, r in resists {
			st.sr_lines << 'R${i + 1} ${r.price:.0f} ${r.count}x'
		}
		for i, s in supports {
			st.sr_lines << 'S${i + 1} ${s.price:.0f} ${s.count}x'
		}
	}
	rows, _, season_ok := seasonality(st.candles, st.prof.season_years)
	if season_ok {
		mut lim := rows.len
		if lim > 3 {
			lim = 3
		}
		for ri in 0 .. lim {
			r := rows[ri]
			st.season_lines << '${r.name} ${signed1(r.mean_pct)}%'
		}
	}
}

fn load_symbol(mut st TuiState, sym2 Symbol, prof2 Profile) {
	st.sym = sym2
	st.prof = prof2
	st.symbols = prof2.symbols
	st.candles = []
	st.sr_lines = []
	st.season_lines = []
	start_refresh(mut st, true)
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
	prof2 := profile_from_config(st.cfg, m)
	if prof2.symbols.len == 0 {
		return
	}
	sym2 := parse_symbol_for(m, prof2.symbols[0]) or { return }
	load_symbol(mut st, sym2, prof2)
}

// switch_to_market moves to another profile market (crypto/idx/us),
// syncs the tabs selection, and loads its first configured symbol.
fn switch_to_market(mut st TuiState, m string) {
	st.tabs.set_selected(market_index(m))
	if st.sym.market == m {
		return
	}
	prof2 := profile_from_config(st.cfg, m)
	if prof2.symbols.len == 0 {
		return
	}
	sym2 := parse_symbol_for(m, prof2.symbols[0]) or { return }
	load_symbol(mut st, sym2, prof2)
}

// palette_commands builds the live command list: profile switches
// and one jump entry per symbol in the current profile.
fn palette_commands(st &TuiState) []string {
	mut cmds := ['Refresh data', 'Clear cache', 'Toggle theme', 'Profile: Crypto', 'Profile: IDX', 'Profile: US']
	for entry in st.symbols {
		s2 := parse_symbol_for(st.sym.market, entry) or { continue }
		cmds << 'Symbol: ${s2.display()}'
	}
	cmds << 'About VOCaS'
	cmds << 'Quit'
	return cmds
}

fn open_palette(mut st TuiState) {
	st.palette.commands = palette_commands(&st)
	st.palette.open()
}

fn run_palette_action(mut st TuiState, cmd string) {
	if cmd == 'Refresh data' {
		start_refresh(mut st, true)
		return
	}
	if cmd == 'Clear cache' {
		os.rm(cache_file_path(st.sym.native)) or {}
		st.toast.show('Cache cleared — refreshing')
		start_refresh(mut st, false)
		return
	}
	if cmd == 'Toggle theme' {
		st.light = !st.light
		st.theme = if st.light { vtui.light_theme() } else { vtui.default_theme() }
		st.toast.show('Theme: ${if st.light { 'light' } else { 'dark' }}')
		return
	}
	if cmd == 'Profile: Crypto' {
		switch_to_market(mut st, 'crypto')
		return
	}
	if cmd == 'Profile: IDX' {
		switch_to_market(mut st, 'idx')
		return
	}
	if cmd == 'Profile: US' {
		switch_to_market(mut st, 'us')
		return
	}
	if cmd == 'Quit' {
		exit(0)
	}
	if cmd.starts_with('Symbol: ') {
		target := cmd['Symbol: '.len..]
		for entry in st.symbols {
			s2 := parse_symbol_for(st.sym.market, entry) or { continue }
			if s2.display() == target {
				load_symbol(mut st, s2, st.prof)
				break
			}
		}
		return
	}
	st.toast.show('VOCaS — research port of NewChronos (P2 TUI)')
}

fn tui_tick(mut st TuiState, elapsed i64) bool {
	mut dirty := false
	if task := st.task {
		if task.is_done() {
			if res := task.poll() {
				if res.len > 0 {
					st.candles = res
					refresh_stats(mut st)
					st.toast.show('Data refreshed (${res.len} candles)')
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

fn tui_key(mut st TuiState, e &tui.Event) bool {
	if st.palette.is_open() {
		handled := st.palette.handle_key(e.code, e.utf8, e.modifiers.has(.ctrl),
			e.modifiers.has(.alt))
		if !st.palette.is_open() && e.code == .enter {
			cmd := st.palette.selected() or { '' }
			if cmd.len > 0 {
				run_palette_action(mut st, cmd)
			}
		}
		return handled
	}
	if e.code == .p && e.modifiers.has(.ctrl) {
		open_palette(mut st)
		return true
	}
	if e.code == .n {
		cycle_symbol(mut st, 1)
		return true
	}
	if e.code == .b {
		cycle_symbol(mut st, -1)
		return true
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
// in the background via start_refresh (cache hit or network).
pub fn run_tui(sym Symbol, prof Profile, days int, start_light bool, cfg UserConfig) ! {
	mut tabs0 := vtui.new_tabs_state(['Crypto', 'IDX', 'US'])
	tabs0.set_selected(market_index(sym.market))
	tw, th := term.get_terminal_size()
	mut st := &TuiState{
		sym:     sym
		prof:    prof
		days:    days
		cfg:     cfg
		symbols: prof.symbols
		term_w:  if tw > 0 { tw } else { 80 }
		term_h:  if th > 0 { th } else { 24 }
		tabs:    tabs0
		palette: vtui.new_command_palette(['Refresh data', 'Toggle theme', 'About VOCaS'])
		toast:   vtui.new_toast('VOCaS TUI — Ctrl+P for commands')
		light:   start_light
		theme:   if start_light { vtui.light_theme() } else { vtui.default_theme() }
	}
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
