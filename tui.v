module main

import os
import term.ui as tui
import v_tui.vtui

// TuiState is the VOCaS terminal UI's state (research phase P2):
// the loaded candles, chart reveal animation, market tabs, the
// command palette, toast, and the active theme.
struct TuiState {
mut:
	sym     Symbol
	prof    Profile
	candles []Candle
	chart   vtui.ChartState
	tabs    vtui.TabsState
	palette vtui.CommandPaletteState
	toast   vtui.ToastState
	theme   vtui.Theme
	light   bool
	task    ?&vtui.Task[[]Candle]
	last_ms i64
	days    int
}

fn fmt_int(v ?f64) string {
	if x := v {
		return '${x:.0f}'
	}
	return 'n/a'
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
	main_col := vtui.container_node(vtui.Layout{
		direction: .column
		grow:      1
		padding:   1
		gap:       1
	}, [
		vtui.tabs_node_t(st.tabs, st.theme),
		vtui.chart_state_node_t(st.chart, window, 48, 8, st.theme),
		vtui.sparkline_node_t(window, 48, st.theme),
		vtui.container_node(vtui.Layout{ direction: .column }, stats),
	])

	mut side_rows := [
		vtui.text_node('PROFILE ${st.prof.name}'),
		vtui.text_node('SMA ${st.prof.sma_periods}'),
		vtui.text_node('EMA ${st.prof.ema_fast}/${st.prof.ema_slow}'),
		vtui.text_node(''),
		vtui.text_node('SYSINFO'),
	]
	for line in sysinfo_lines() {
		side_rows << vtui.text_node(line)
	}
	side_rows[0].fg = st.theme.dim_fg
	side_rows[4].fg = st.theme.dim_fg
	sidebar := vtui.box(vtui.Layout{
		direction: .column
		width:     26
		padding:   1
		gap:       0
	}, tui.Color{ r: 40, g: 44, b: 52 }, side_rows)

	body := vtui.container_node(vtui.Layout{
		direction: .row
		grow:      1
		padding:   1
		gap:       1
	}, [main_col, sidebar])

	footer := vtui.box(vtui.Layout{
		direction: .row
		height:    3
		padding:   1
		align:     .center
	}, st.theme.accent, [
		vtui.help_node_t(['Ctrl+P palette', 'Tab focus', 'Up/Down tabs', 'Q quit'], st.theme),
	])

	mut palette := vtui.command_palette_node_t(st.palette, st.theme)
	palette.layout.absolute = true
	palette.layout.offset_x = 24
	palette.layout.offset_y = 9
	mut toast := vtui.toast_node_t(st.toast, 46, st.theme)
	toast.layout.absolute = true
	toast.layout.offset_x = 30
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

fn run_palette_action(mut st TuiState, cmd string) {
	match cmd {
		'Refresh data' {
			start_refresh(mut st, true)
		}
		'Toggle theme' {
			st.light = !st.light
			st.theme = if st.light { vtui.light_theme() } else { vtui.default_theme() }
			st.toast.show('Theme: ${if st.light { 'light' } else { 'dark' }}')
		}
		else {
			st.toast.show('VOCaS — research port of NewChronos (P2 TUI)')
		}
	}
}

fn tui_tick(mut st TuiState, elapsed i64) bool {
	mut dirty := false
	if task := st.task {
		if task.is_done() {
			if res := task.poll() {
				if res.len > 0 {
					st.candles = res
					st.chart = vtui.new_chart_state()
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
	if st.chart.reveal < 1.0 {
		st.chart.advance()
		dirty = true
	}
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
		st.palette.open()
		return true
	}
	return st.tabs.handle_key(e.code)
}

// run_tui starts the VOCaS terminal UI immediately; candles load
// in the background via start_refresh (cache hit or network).
pub fn run_tui(sym Symbol, prof Profile, days int, start_light bool) ! {
	mut st := &TuiState{
		sym:     sym
		prof:    prof
		days:    days
		tabs:    vtui.new_tabs_state(['Chart', 'Stats', 'Sysinfo'])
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
	app.on_tick = fn [mut st] (elapsed i64, _ i64) bool { return tui_tick(mut st, elapsed) }
	app.on_key = fn [mut st] (e &tui.Event) bool { return tui_key(mut st, e) }
	app.run()!
}
