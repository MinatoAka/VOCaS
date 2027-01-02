module main

import v_tui.vtui
import v_tui.vtui.lowlevel as ll

fn test_sysinfo_lines_present() {
	lines := sysinfo_lines()
	assert lines.len >= 2
}

fn test_build_tree_shape() {
	st := &TuiState{
		sym: Symbol{
			market: 'crypto'
			code:   'BTC'
			quote:  'IDR'
			native: 'BTCIDR'
		}
		prof: profile_for('crypto')
		candles: [
			Candle{ date: '2026-12-30', close: 100.0 },
			Candle{ date: '2026-12-31', close: 110.0 },
			Candle{ date: '2027-01-01', close: 120.0 },
		]
		tabs:    vtui.new_tabs_state(['Chart', 'Stats', 'Sysinfo'])
		palette: vtui.new_command_palette(['Refresh data'])
		toast:   vtui.new_toast('hi')
		theme:   vtui.default_theme()
	}
	root := build_tree(st)
	// header, body, footer, palette (empty when closed), toast
	assert root.children.len == 5
}

fn test_palette_commands_include_profiles_and_symbols() {
	mut st := &TuiState{
		sym: Symbol{
			market: 'crypto'
			code:   'BTC'
			quote:  'IDR'
			native: 'BTCIDR'
		}
		prof:    profile_for('crypto')
		symbols: ['BTC/IDR', 'ETH/IDR', 'SOL/IDR']
		tabs:    vtui.new_tabs_state(['Crypto', 'IDX', 'US'])
		palette: vtui.new_command_palette(['Refresh data'])
		theme:   vtui.default_theme()
	}
	cmds := palette_commands(st)
	assert 'Profil IDX (Yahoo)' in cmds
	assert 'Profil US/Yahoo universal' in cmds
	assert 'Buka simbol…' in cmds
	assert 'Tutup tab' in cmds
	assert 'Keluar' in cmds
	// Symbol mode lists open tabs first, then the catalog.
	st.palette_mode = 'symbol'
	scmds := palette_commands(st)
	assert scmds[0] == 'BTC/IDR · Bitcoin'
	assert 'ETH/IDR · Ethereum · ethereum ether eth' !in scmds
	assert 'DOGE/IDR · Dogecoin · dogecoin doge meme' in scmds
	cw, chh, wide := chart_dims(100, 30)
	assert cw == 53 && chh == 8 && wide
	cw2, chh2, wide2 := chart_dims(50, 20)
	assert cw2 == 33 && chh2 == 4 && !wide2
}

fn test_market_and_symbol_helpers() {
	assert market_index('crypto') == 0 && market_index('idx') == 1 && market_index('us') == 2
	assert market_at(1) == 'idx' && market_at(2) == 'us' && market_at(9) == 'crypto'
	syms := ['BTC/IDR', 'ETH/IDR', 'SOL/IDR']
	assert find_symbol_index(syms, 'crypto', 'ETHIDR') == 1
	assert find_symbol_index(syms, 'crypto', 'DOGEIDR') == -1
	mut prof := profile_for('crypto')
	prof.symbols = syms
	assert prof.symbols.len == 3
}

fn test_build_tree_empty_candles_loading() {
	st := &TuiState{
		sym: Symbol{
			market: 'crypto'
			code:   'BTC'
			quote:  'IDR'
			native: 'BTCIDR'
		}
		prof:    profile_for('crypto')
		tabs:    vtui.new_tabs_state(['Chart'])
		palette: vtui.new_command_palette(['Refresh data'])
		toast:   vtui.new_toast('hi')
		theme:   vtui.default_theme()
	}
	root := build_tree(st)
	assert root.children.len == 5
}

fn test_build_theme_registry() {
	dark := build_theme('dark')
	assert dark.name == 'dark' && dark.dark && dark.label == 'Tokyo Night'
	assert dark.theme.accent.r == 0x7A && dark.theme.accent.g == 0xA2 && dark.theme.accent.b == 0xF7
	light := build_theme('light')
	assert !light.dark && light.bg.r > 200
	assert build_theme('nope').name == 'dark'
	mono := build_theme('mono')
	assert mono.bg.r == 0 && mono.bg.g == 0 && mono.bg.b == 0
	// Light accents (Tokyo Night) get black text on accent fills
	// (vtui.contrast_fg picks by WCAG ratio); deep accents keep white.
	assert dark.theme.accent_fg.r == 0 && dark.theme.accent_fg.g == 0 && dark.theme.accent_fg.b == 0
	assert light.theme.accent_fg.r == 255
	assert theme_name_by_label('Dracula') == 'dracula'
	assert theme_name_by_label('Nope') == 'dark'
}

fn test_suggestion_name_catalog() {
	assert suggestion_name('crypto', 'BTC/IDR') == 'Bitcoin'
	assert suggestion_name('idx', 'BBCA.JK') == 'Bank BCA'
	assert suggestion_name('us', '^GSPC') == 'S&P 500'
	assert suggestion_name('us', 'XXXX') == ''
}

fn test_nominal_formats() {
	assert fmt_full(1234567.0) == '1.234.567'
	assert fmt_full(999.0) == '999'
	assert fmt_full(0.0) == '0'
	assert fmt_idr(873250000.0) == 'Rp 873.250.000'
	assert fmt_usd(337.5) == '$337.50'
	assert fmt_usd(67000.5) == '$67,000.50'
	assert fmt_usd(1.05) == '$1.05'
	assert cur_fmt('IDR', 1500.0) == 'Rp 1.500'
	assert cur_fmt('USD', 1500.0) == '$1,500.00'
	assert cur_fmt('USDT', 1.5) == '$1.50'
}

fn test_spark_str_edges() {
	assert spark_str([1.0, 2.0], 3) == ''
	s := spark_str([0.0, 10.0], 4)
	r := s.runes()
	assert r.len == 4 && r[0] == `▁` && r[3] == `█`
	assert spark_str([5.0, 5.0], 4).runes()[0] == `▁`
}

fn test_set_chart_days_clamp() {
	mut st := &TuiState{
		toast:      vtui.new_toast('x')
		chart_days: 90
	}
	set_chart_days(mut st, 5)
	assert st.chart_days == 90
	set_chart_days(mut st, 120)
	assert st.chart_days == 120
	set_chart_days(mut st, 999)
	assert st.chart_days == 120
}

fn test_open_close_tab_state() {
	mut candles := []Candle{}
	mut y := 2023
	mut m := 1
	mut d := 1
	for i in 0 .. 120 {
		ms := if m < 10 { '0${m}' } else { '${m}' }
		ds := if d < 10 { '0${d}' } else { '${d}' }
		candles << Candle{
			date:   '${y}-${ms}-${ds}'
			open:   100.0
			high:   101.0
			low:    99.0
			close:  100.0 + f64(i % 13)
			volume: 1000.0
		}
		d++
		if d > days_in_month(y, m) {
			d = 1
			m++
			if m > 12 {
				m = 1
				y++
			}
		}
	}
	mut st := &TuiState{
		sym: Symbol{
			market: 'crypto'
			code:   'BTC'
			quote:  'IDR'
			native: 'BTCIDR'
		}
		prof:    profile_for('crypto')
		symbols: ['BTC/IDR', 'ETH/IDR']
		symbols_by_market: {
			'crypto': ['BTC/IDR', 'ETH/IDR']
		}
		mem: {
			'BTCIDR':  candles
			'ETHIDR':  candles
			'DOGEIDR': candles
		}
		tabs:       vtui.new_tabs_state(['Crypto', 'IDX', 'US'])
		palette:    vtui.new_command_palette(['x'])
		toast:      vtui.new_toast('x')
		theme:      vtui.default_theme()
		chart_days: 90
	}
	// Already-open symbol: activate only, no duplicate entry.
	open_symbol_input(mut st, 'ETH/IDR')
	assert st.symbols.len == 2 && st.sym.native == 'ETHIDR'
	// New symbol: appended and loaded from session memory.
	open_symbol_input(mut st, 'DOGE')
	assert st.symbols.len == 3 && st.sym.native == 'DOGEIDR'
	// Close active tab: neighbor at same position takes over.
	close_tab(mut st)
	assert st.symbols.len == 2 && st.sym.native == 'ETHIDR'
	close_tab(mut st)
	assert st.symbols.len == 1 && st.sym.native == 'BTCIDR'
	// The last tab of a profile cannot be closed.
	close_tab(mut st)
	assert st.symbols.len == 1 && st.sym.native == 'BTCIDR'
}

fn test_pack_span_groups_atomic() {
	fg := vtui.default_theme().fg
	mut groups := [][]vtui.Span{}
	groups << [sp('20 Rp 111.111 ', fg)]
	groups << [sp('50 Rp 222.222 ', fg)]
	groups << [sp('200 Rp 333.333', fg)]
	lines := pack_span_groups([spb('SMA ', fg)], groups, 24, '    ', '   ', fg)
	assert lines.len >= 2
	for ln in lines {
		assert spans_width(ln.spans) <= 24
	}
	mut joined := ''
	for ln in lines {
		for s in ln.spans {
			joined += s.text
		}
		joined += '|'
	}
	// Groups stay intact on one line (never split mid-period).
	assert joined.contains('200 Rp 333.333')
	assert joined.contains('50 Rp 222.222')
}

fn snapshot_at(st &TuiState, w int, h int) string {
	mut root := build_tree(st)
	vtui.layout_root(mut root, w, h)
	mut b := ll.new_cell_buffer(w, h)
	vtui.paint_node(mut b, root, st.theme.bg)
	return vtui.snapshot_text(&b)
}

fn test_snapshot_layout_sizes() {
	mut candles := []Candle{}
	for i in 0 .. 220 {
		close := 850_000_000.0 + f64((i * 7919) % 90000) * 100.0
		candles << Candle{
			date:   '2027-01-02'
			open:   close
			high:   close * 1.01
			low:    close * 0.99
			close:  close
			volume: 1234567.0
		}
	}
	mut st := &TuiState{
		sym: Symbol{
			market: 'crypto'
			code:   'BTC'
			quote:  'IDR'
			native: 'BTCIDR'
		}
		prof:       profile_for('crypto')
		candles:    candles
		symbols:    ['BTC/IDR', 'ETH/IDR', 'SOL/IDR']
		tabs:       vtui.new_tabs_state(['Crypto', 'IDX', 'US'])
		palette:    vtui.new_command_palette(['Refresh data'])
		toast:      vtui.new_toast('hi')
		theme:      build_theme('dark').theme
		chart_days: 90
	}
	// 64x24: frame complete, official nominals visible, footer on screen.
	st.term_w = 64
	st.term_h = 24
	st.main_scroll = 0
	cap64 := snapshot_at(st, 64, 24)
	assert cap64.split('\n').len == 24
	assert cap64.contains('Rp ')
	assert cap64.contains('SMA')
	assert cap64.contains('Ctrl+P')
	assert !cap64.contains('Loading')
	// 80x24: SMA 200 wraps whole onto line 2, not clipped.
	st.term_w = 80
	cap80 := snapshot_at(st, 80, 24)
	assert cap80.split('\n').len == 24
	assert cap80.contains('200 Rp ')
	// Scrolled 80x24 pages: EMA/tren and OHLCV/Vol blocks appear
	// intact on some page (exact row shifts with meta wrap length).
	mut found_tren := false
	mut found_vol := false
	for sc in [0, 4, 8, 12, 16, 20] {
		st.main_scroll = sc
		page := snapshot_at(st, 80, 24)
		if page.contains('tren') {
			found_tren = true
		}
		if page.contains('Vol ') {
			found_vol = true
		}
	}
	assert found_tren && found_vol
	st.main_scroll = 0
	// 120x40: wide frame shows SMA line and OHLCV without wrapping splits.
	st.term_w = 120
	st.term_h = 40
	st.main_scroll = 0
	cap120 := snapshot_at(st, 120, 40)
	assert cap120.split('\n').len == 40
	assert cap120.contains('200 Rp ')
	assert cap120.contains('Vol ')
	assert cap120.contains('tren')
	for row in cap120.split('\n') {
		mut w := 0
		for g in vtui.split_graphemes(row) {
			w += vtui.grapheme_width(g)
		}
		assert w <= 120
	}
}
