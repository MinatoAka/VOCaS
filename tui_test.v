module main

import v_tui.vtui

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
