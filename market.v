module main

// Symbol mirrors internal/market.Symbol in the Go oracle.
pub struct Symbol {
pub mut:
	market string // 'crypto' | 'idx' | 'us'
	code   string
	quote  string // IDR/USDT crypto, IDR idx, USD us
	native string // BTCIDR, BBCA.JK, AAPL, ^GSPC, ...
}

pub fn (s Symbol) display() string {
	if s.market == 'crypto' {
		return '${s.code}/${s.quote}'
	}
	return s.code
}

fn valid_code(s string) bool {
	if s.len < 2 || s.len > 12 {
		return false
	}
	for r in s.runes() {
		if (r < `A` || r > `Z`) && (r < `0` || r > `9`) {
			return false
		}
	}
	return true
}

fn valid_yahoo_code(s string) bool {
	if s.len < 1 || s.len > 20 {
		return false
	}
	mut body := s
	if body.ends_with('=X') {
		body = body[..body.len - 2]
	} else if body.contains('=') {
		return false
	}
	if body.len == 0 {
		return false
	}
	nrunes := body.runes().len
	for i, r in body.runes() {
		if (r >= `A` && r <= `Z`) || (r >= `0` && r <= `9`) {
			continue
		}
		if r == `^` && i == 0 {
			continue
		}
		if (r == `-` || r == `.`) && i > 0 && i < nrunes - 1 {
			continue
		}
		return false
	}
	return true
}

fn idx_symbol(code string) !Symbol {
	if !valid_code(code) {
		return error('invalid stock code: ${code}')
	}
	return Symbol{
		market: 'idx'
		code:   code
		quote:  'IDR'
		native: '${code}.JK'
	}
}

fn us_symbol(code_in string) !Symbol {
	mut code := code_in.to_upper().trim_space()
	if code.starts_with('$') {
		code = code[1..]
	}
	code = code.replace('%5E', '^')
	// Single-letter class suffix: BRK.B -> BRK-B (Yahoo form).
	dot_idx := code.last_index('.') or { -1 }
	if dot_idx > 0 && code.len - dot_idx - 1 == 1 {
		code = code[..dot_idx] + '-' + code[dot_idx + 1..]
	}
	if !valid_yahoo_code(code) {
		return error('invalid Yahoo symbol: ${code}')
	}
	return Symbol{
		market: 'us'
		code:   code
		quote:  'USD'
		native: code
	}
}

fn crypto_symbol(v string) !Symbol {
	if v == 'USD' || v == 'USDC' {
		return error('unsupported symbol: ${v}')
	}
	mut code := ''
	mut quote := ''
	if v.contains('/') {
		parts := v.split('/')
		code = parts[0]
		quote = parts[1]
	} else if v.ends_with('USDT') {
		code = v[..v.len - 4]
		quote = 'USDT'
	} else if v.ends_with('IDR') {
		code = v[..v.len - 3]
		quote = 'IDR'
	} else {
		code = v
		quote = 'IDR'
	}
	if quote != 'IDR' && quote != 'USDT' {
		return error('unsupported quote: ${quote}')
	}
	if !valid_code(code) {
		return error('invalid symbol code: ${code}')
	}
	return Symbol{
		market: 'crypto'
		code:   code
		quote:  quote
		native: '${code}${quote}'
	}
}

fn trim_any_suffix(v string, suffixes []string) (string, bool) {
	for suf in suffixes {
		if v.ends_with(suf) {
			code := v[..v.len - suf.len]
			if code.len > 0 {
				return code, true
			}
		}
	}
	return '', false
}

// parse_symbol_for ports market.ParseFor: explicit exchange
// suffixes win over the active market; bare codes follow `active`
// ('crypto' default, 'idx', or 'us').
pub fn parse_symbol_for(active string, raw string) !Symbol {
	v := raw.to_upper().trim_space().replace(' ', '').replace('%5E', '^')
	if v.len == 0 {
		return error('empty symbol')
	}
	suf_code, suf_ok := trim_any_suffix(v, ['.JK', ':JKT', ':IDX'])
	if suf_ok {
		return idx_symbol(suf_code)
	}
	suf_code2, suf_ok2 := trim_any_suffix(v, ['.US', ':NSQ', ':NASDAQ', ':NYSE'])
	if suf_ok2 {
		return us_symbol(suf_code2)
	}
	if v.starts_with('$') {
		return us_symbol(v[1..])
	}
	if v.starts_with('^') || v.ends_with('=X') || v.contains('.') {
		return us_symbol(v)
	}
	match active {
		'idx' { return idx_symbol(v) }
		'us' { return us_symbol(v) }
		else { return crypto_symbol(v) }
	}
}
