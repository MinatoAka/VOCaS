module main

import term.ui as tui
import v_tui.vtui

// Theme registry ported from the NewChronos oracle
// (internal/tui/theme.go): same names, labels, and colors. The
// picker and --theme/config values use the registry names.

struct ThemeSpec {
	name     string
	label    string
	dark     bool
	mono     bool
	accent   string
	muted    string
	text     string
	border   string
	tabbg    string
	up       string
	down     string
	warn     string
	statusbg string
}

fn theme_specs() []ThemeSpec {
	return [
		ThemeSpec{
			name: 'dark'
			label: 'Tokyo Night'
			dark: true
			accent: '#7AA2F7'
			muted: '#898E99'
			text: '#C0CAF5'
			border: '#2A2F3A'
			tabbg: '#24283B'
			up: '#9ECE6A'
			down: '#F7768E'
			warn: '#E0AF68'
			statusbg: '#1F2335'
		},
		ThemeSpec{
			name: 'light'
			label: 'Light'
			dark: false
			accent: '#2A64D4'
			muted: '#626976'
			text: '#1F2430'
			border: '#C9D1DC'
			tabbg: '#DCE7FF'
			up: '#0B7954'
			down: '#BC3D3D'
			warn: '#AD5009'
			statusbg: '#E9EEF6'
		},
		ThemeSpec{
			name: 'catppuccin'
			label: 'Catppuccin Mocha'
			dark: true
			accent: '#89B4FA'
			muted: '#7F849C'
			text: '#CDD6F4'
			border: '#313244'
			tabbg: '#313244'
			up: '#A6E3A1'
			down: '#F38BA8'
			warn: '#F9E2AF'
			statusbg: '#181825'
		},
		ThemeSpec{
			name: 'gruvbox'
			label: 'Gruvbox Dark'
			dark: true
			accent: '#83A598'
			muted: '#9D8F82'
			text: '#EBDBB2'
			border: '#3C3836'
			tabbg: '#3C3836'
			up: '#B8BB26'
			down: '#FB5844'
			warn: '#FABD2F'
			statusbg: '#282828'
		},
		ThemeSpec{
			name: 'nord'
			label: 'Nord'
			dark: true
			accent: '#88C0D0'
			muted: '#95A0B4'
			text: '#D8DEE9'
			border: '#3B4252'
			tabbg: '#3B4252'
			up: '#A3BE8C'
			down: '#D18D94'
			warn: '#EBCB8B'
			statusbg: '#2E3440'
		},
		ThemeSpec{
			name: 'dracula'
			label: 'Dracula'
			dark: true
			accent: '#BD93F9'
			muted: '#8894BA'
			text: '#F8F8F2'
			border: '#44475A'
			tabbg: '#44475A'
			up: '#50FA7B'
			down: '#FF5555'
			warn: '#F1FA8C'
			statusbg: '#282A36'
		},
		ThemeSpec{
			name: 'onedark'
			label: 'One Dark'
			dark: true
			accent: '#61AFEF'
			muted: '#8A8F98'
			text: '#ABB2BF'
			border: '#3E4451'
			tabbg: '#2C313A'
			up: '#98C379'
			down: '#E06C75'
			warn: '#E5C07B'
			statusbg: '#21252B'
		},
		ThemeSpec{
			name: 'solarized'
			label: 'Solarized Dark'
			dark: true
			accent: '#3C97D7'
			muted: '#7A8C93'
			text: '#839496'
			border: '#073642'
			tabbg: '#073642'
			up: '#859900'
			down: '#E56765'
			warn: '#B58900'
			statusbg: '#002B36'
		},
		ThemeSpec{
			name: 'github'
			label: 'GitHub Light'
			dark: false
			accent: '#0969DA'
			muted: '#57606A'
			text: '#24292F'
			border: '#D0D7DE'
			tabbg: '#DDF4FF'
			up: '#1A7F37'
			down: '#CF222E'
			warn: '#9A6700'
			statusbg: '#F6F8FA'
		},
		ThemeSpec{
			name: 'mono'
			label: 'Monochrome'
			dark: true
			mono: true
			accent: '#AAAAAA'
			muted: '#888888'
			text: '#FFFFFF'
			border: '#444444'
			tabbg: '#111111'
			up: '#FFFFFF'
			down: '#888888'
			warn: '#BBBBBB'
			statusbg: '#000000'
		},
	]
}

fn hex_digit(c u8) int {
	if c >= `0` && c <= `9` {
		return int(c - `0`)
	}
	if c >= `A` && c <= `F` {
		return int(c - `A`) + 10
	}
	if c >= `a` && c <= `f` {
		return int(c - `a`) + 10
	}
	return 0
}

fn hex_pair(s string, i int) int {
	if i + 1 >= s.len {
		return 0
	}
	return hex_digit(s[i]) * 16 + hex_digit(s[i + 1])
}

fn hexcol(s string) tui.Color {
	if s.len != 7 || s[0] != `#` {
		return tui.Color{}
	}
	return tui.Color{
		r: u8(hex_pair(s, 1))
		g: u8(hex_pair(s, 3))
		b: u8(hex_pair(s, 5))
	}
}

// BuiltTheme is a registry theme mapped onto vtui.Theme plus the
// extra colors the VOCaS layout needs (root bg, sidebar bg, and
// the up/down/warn accents from the oracle spec).
struct BuiltTheme {
	name  string
	label string
	dark  bool
	theme vtui.Theme
	bg    tui.Color
	side  tui.Color
	up    tui.Color
	down  tui.Color
	warn  tui.Color
}

// build_theme resolves a registry name; unknown names fall back to
// 'dark' (oracle NewTheme behavior).
fn build_theme(name string) BuiltTheme {
	specs := theme_specs()
	mut spec := specs[0]
	for s in specs {
		if s.name == name {
			spec = s
			break
		}
	}
	mut th := vtui.default_theme()
	th.fg = hexcol(spec.text)
	th.dim_fg = hexcol(spec.muted)
	th.accent = hexcol(spec.accent)
	// Text on accent-filled widgets (toast) must contrast with
	// the accent itself: light accents (Tokyo Night, Dracula)
	// need dark text, deep accents keep white.
	acc := hexcol(spec.accent)
	lum := 0.299 * f64(acc.r) + 0.587 * f64(acc.g) + 0.114 * f64(acc.b)
	th.accent_fg = if lum > 150 { tui.Color{ r: 31, g: 36, b: 48 } } else { tui.Color{ r: 255, g: 255, b: 255 } }
	th.border = hexcol(spec.border)
	th.bg = hexcol(spec.statusbg)
	return BuiltTheme{
		name:  spec.name
		label: spec.label
		dark:  spec.dark
		theme: th
		bg:    hexcol(spec.statusbg)
		side:  hexcol(spec.tabbg)
		up:    hexcol(spec.up)
		down:  hexcol(spec.down)
		warn:  hexcol(spec.warn)
	}
}

fn theme_name_by_label(label string) string {
	for s in theme_specs() {
		if s.label == label {
			return s.name
		}
	}
	return 'dark'
}

// Symbol suggestion catalogs ported from the oracle
// (internal/tui/suggest.go): same tickers, names, and keywords,
// same order (earlier items win ties).

struct Suggestion {
	ticker   string
	name     string
	keywords string
}

fn symbol_catalog(market string) []Suggestion {
	return match market {
		'idx' { catalog_idx() }
		'us' { catalog_us() }
		else { catalog_crypto() }
	}
}

// suggestion_name finds the catalog display name for a ticker
// (case-insensitive); empty when not in the catalog.
fn suggestion_name(market string, ticker string) string {
	for s in symbol_catalog(market) {
		if s.ticker.to_upper() == ticker.to_upper() {
			return s.name
		}
	}
	return ''
}

fn catalog_crypto() []Suggestion {
	return [
		Suggestion{ ticker: 'BTC/IDR', name: 'Bitcoin', keywords: 'bitcoin btc' },
		Suggestion{ ticker: 'ETH/IDR', name: 'Ethereum', keywords: 'ethereum ether eth' },
		Suggestion{ ticker: 'SOL/IDR', name: 'Solana', keywords: 'solana sol' },
		Suggestion{ ticker: 'XRP/IDR', name: 'Ripple (XRP)', keywords: 'ripple xrp' },
		Suggestion{ ticker: 'DOGE/IDR', name: 'Dogecoin', keywords: 'dogecoin doge meme' },
		Suggestion{ ticker: 'ADA/IDR', name: 'Cardano', keywords: 'cardano ada' },
		Suggestion{ ticker: 'BNB/IDR', name: 'BNB (Binance Coin)', keywords: 'binance coin bnb' },
		Suggestion{ ticker: 'LINK/IDR', name: 'Chainlink', keywords: 'chainlink link oracle' },
		Suggestion{ ticker: 'DOT/IDR', name: 'Polkadot', keywords: 'polkadot dot' },
		Suggestion{ ticker: 'LTC/IDR', name: 'Litecoin', keywords: 'litecoin ltc' },
		Suggestion{ ticker: 'BCH/IDR', name: 'Bitcoin Cash', keywords: 'bitcoin cash bch' },
		Suggestion{ ticker: 'AVAX/IDR', name: 'Avalanche', keywords: 'avalanche avax' },
		Suggestion{ ticker: 'NEAR/IDR', name: 'Near Protocol', keywords: 'near protocol near' },
		Suggestion{ ticker: 'ATOM/IDR', name: 'Cosmos', keywords: 'cosmos atom kripto' },
		Suggestion{ ticker: 'UNI/IDR', name: 'Uniswap', keywords: 'uniswap uni dex' },
		Suggestion{ ticker: 'XLM/IDR', name: 'Stellar', keywords: 'stellar xlm lumen' },
		Suggestion{ ticker: 'TRX/IDR', name: 'Tron', keywords: 'tron trx' },
		Suggestion{ ticker: 'ETC/IDR', name: 'Ethereum Classic', keywords: 'ethereum classic etc' },
	]
}

fn catalog_idx() []Suggestion {
	return [
		Suggestion{ ticker: 'BBCA.JK', name: 'Bank BCA', keywords: 'bca bank central asia' },
		Suggestion{ ticker: 'BBRI.JK', name: 'Bank BRI', keywords: 'bri bank rakyat indonesia' },
		Suggestion{ ticker: 'BMRI.JK', name: 'Bank Mandiri', keywords: 'mandiri bank' },
		Suggestion{ ticker: 'BBNI.JK', name: 'Bank BNI', keywords: 'bni bank negara indonesia' },
		Suggestion{ ticker: 'TLKM.JK', name: 'Telkom Indonesia', keywords: 'telkom telekomunikasi' },
		Suggestion{ ticker: 'ASII.JK', name: 'Astra International', keywords: 'astra asii otomotif' },
		Suggestion{ ticker: 'GOTO.JK', name: 'GoTo Gojek Tokopedia', keywords: 'goto gojek tokopedia' },
		Suggestion{ ticker: 'AMMN.JK', name: 'Amman Mineral', keywords: 'amman mineral tambang tembaga' },
		Suggestion{ ticker: 'BYAN.JK', name: 'Bayan Resources', keywords: 'bayan batubara' },
		Suggestion{ ticker: 'ITMG.JK', name: 'Indo Tambangraya', keywords: 'itmg batubara tambang' },
		Suggestion{ ticker: 'PTBA.JK', name: 'Bukit Asam', keywords: 'ptba bukit asam batubara tambang' },
		Suggestion{ ticker: 'MEDC.JK', name: 'Medco Energi', keywords: 'medco energi minyak gas' },
		Suggestion{ ticker: 'UNTR.JK', name: 'United Tractors', keywords: 'untr united tractors' },
		Suggestion{ ticker: 'ICBP.JK', name: 'Indofood CBP', keywords: 'icbp indofood cbp mi instan' },
		Suggestion{ ticker: 'INDF.JK', name: 'Indofood Sukses Makmur', keywords: 'indf indofood' },
		Suggestion{ ticker: 'KLBF.JK', name: 'Kalbe Farma', keywords: 'klbf kalbe farmasi obat' },
		Suggestion{ ticker: 'GGRM.JK', name: 'Gudang Garam', keywords: 'ggrm gudang garam rokok' },
		Suggestion{ ticker: 'HMSP.JK', name: 'HM Sampoerna', keywords: 'hmsp sampoerna rokok' },
		Suggestion{ ticker: 'EXCL.JK', name: 'XL Axiata', keywords: 'excl xl axiata telekomunikasi' },
		Suggestion{ ticker: 'ISAT.JK', name: 'Indosat Ooredoo', keywords: 'isat indosat ooredoo telekomunikasi' },
		Suggestion{ ticker: 'SMGR.JK', name: 'Semen Indonesia', keywords: 'smgr semen indonesia' },
		Suggestion{ ticker: 'INTP.JK', name: 'Indocement', keywords: 'intp indocement semen' },
		Suggestion{ ticker: 'JSMR.JK', name: 'Jasa Marga', keywords: 'jsmr jasa marga jalan tol' },
		Suggestion{ ticker: 'PGAS.JK', name: 'Perusahaan Gas Negara', keywords: 'pgas perusahaan gas negara' },
		Suggestion{ ticker: 'ANTM.JK', name: 'Aneka Tambang', keywords: 'antm aneka tambang emas' },
		Suggestion{ ticker: 'INCO.JK', name: 'Vale Indonesia', keywords: 'inco vale nikel tambang' },
		Suggestion{ ticker: 'TINS.JK', name: 'Timah', keywords: 'tins timah tambang' },
		Suggestion{ ticker: 'MDKA.JK', name: 'Merdeka Copper Gold', keywords: 'mdka merdeka copper emas tambang' },
		Suggestion{ ticker: 'BRPT.JK', name: 'Barito Pacific', keywords: 'brpt barito pacific petrokimia' },
		Suggestion{ ticker: 'BREN.JK', name: 'Barito Renewables', keywords: 'bren barito renewables energi' },
		Suggestion{ ticker: 'TPIA.JK', name: 'Chandra Asri', keywords: 'tpia chandra asri petrokimia' },
		Suggestion{ ticker: 'AMRT.JK', name: 'Sumber Alfaria (Alfamart)', keywords: 'amrt alfamart sumber alfaria ritel' },
		Suggestion{ ticker: 'ACES.JK', name: 'Ace Hardware', keywords: 'aces ace hardware ritel' },
		Suggestion{ ticker: 'ERAA.JK', name: 'Erajaya', keywords: 'eraa erajaya ritel ponsel' },
		Suggestion{ ticker: 'MAPI.JK', name: 'Mitra Adiperkasa', keywords: 'mapi mitra adiperkasa ritel' },
		Suggestion{ ticker: 'MYOR.JK', name: 'Mayora Indah', keywords: 'myor mayora makanan' },
		Suggestion{ ticker: 'ROTI.JK', name: 'Nippon Indosari', keywords: 'roti nippon indosari sari roti' },
		Suggestion{ ticker: 'SIDO.JK', name: 'Sido Muncul', keywords: 'sido sido muncul herbal' },
		Suggestion{ ticker: 'KAEF.JK', name: 'Kimia Farma', keywords: 'kaef kimia farma farmasi' },
		Suggestion{ ticker: 'CPIN.JK', name: 'Charoen Pokphand', keywords: 'cpin charoen pokphand pakan ayam' },
		Suggestion{ ticker: 'JPFA.JK', name: 'Japfa Comfeed', keywords: 'jpfa japfa comfeed pakan ayam' },
		Suggestion{ ticker: 'AALI.JK', name: 'Astra Agro Lestari', keywords: 'aali astra agro sawit perkebunan' },
		Suggestion{ ticker: 'LSIP.JK', name: 'PP London Sumatra', keywords: 'lsip london sumatra sawit perkebunan' },
		Suggestion{ ticker: 'BSDE.JK', name: 'Bumi Serpong Damai', keywords: 'bsde bumi serpong damai bsd properti' },
		Suggestion{ ticker: 'CTRA.JK', name: 'Ciputra Development', keywords: 'ctra ciputra properti' },
		Suggestion{ ticker: 'SMRA.JK', name: 'Summarecon Agung', keywords: 'smra summarecon properti' },
	]
}

fn catalog_us() []Suggestion {
	return [
		Suggestion{ ticker: '^GSPC', name: 'S&P 500', keywords: 'sp500 s&p500 snp500 standard poor' },
		Suggestion{ ticker: '^DJI', name: 'Dow Jones (Dow 30)', keywords: 'dow jones industrial average dow30 dow 30' },
		Suggestion{ ticker: '^IXIC', name: 'Nasdaq Composite', keywords: 'nasdaq composite nasdaq' },
		Suggestion{ ticker: '^NDX', name: 'Nasdaq-100', keywords: 'nasdaq 100 nasdaq100 ndx' },
		Suggestion{ ticker: '^RUT', name: 'Russell 2000', keywords: 'russell 2000 rut small cap' },
		Suggestion{ ticker: '^NYA', name: 'NYSE Composite', keywords: 'nyse composite nya' },
		Suggestion{ ticker: '^VIX', name: 'CBOE Volatility Index', keywords: 'vix volatility ketakutan fear index' },
		Suggestion{ ticker: '^JKSE', name: 'IHSG (IDX Composite)', keywords: 'ihsg jkse jakarta composite bei bursa efek indonesia gabungan universal' },
		Suggestion{ ticker: '^FTSE', name: 'FTSE 100', keywords: 'ftse 100 london inggris uk' },
		Suggestion{ ticker: '^N225', name: 'Nikkei 225', keywords: 'nikkei 225 n225 jepang japan' },
		Suggestion{ ticker: '^HSI', name: 'Hang Seng', keywords: 'hang seng hsi hong kong' },
		Suggestion{ ticker: '^GDAXI', name: 'DAX 40', keywords: 'dax jerman germany gdaxi' },
		Suggestion{ ticker: '^FCHI', name: 'CAC 40', keywords: 'cac 40 fchi paris perancis france' },
		Suggestion{ ticker: '^KS11', name: 'KOSPI', keywords: 'kospi ks11 korea selatan' },
		Suggestion{ ticker: '^AXJO', name: 'S&P/ASX 200', keywords: 'asx 200 axjo australia' },
		Suggestion{ ticker: '^GSPTSE', name: 'S&P/TSX Composite', keywords: 'tsx gsptse kanada canada' },
		Suggestion{ ticker: '^BSESN', name: 'SENSEX', keywords: 'sensex bsesn india bse' },
		Suggestion{ ticker: '^BVSP', name: 'Bovespa', keywords: 'bvsp brasil brazil' },
		Suggestion{ ticker: '^STOXX50E', name: 'Euro Stoxx 50', keywords: 'euro stoxx 50 stoxx50e eropa europe' },
		Suggestion{ ticker: 'AAPL', name: 'Apple', keywords: 'apple iphone aapl' },
		Suggestion{ ticker: 'MSFT', name: 'Microsoft', keywords: 'microsoft windows msft' },
		Suggestion{ ticker: 'NVDA', name: 'Nvidia', keywords: 'nvidia nvda gpu ai' },
		Suggestion{ ticker: 'AMZN', name: 'Amazon', keywords: 'amzn belanja online' },
		Suggestion{ ticker: 'GOOGL', name: 'Alphabet (Google)', keywords: 'google alphabet googl youtube' },
		Suggestion{ ticker: 'META', name: 'Meta Platforms', keywords: 'meta facebook instagram whatsapp' },
		Suggestion{ ticker: 'TSLA', name: 'Tesla', keywords: 'tesla tsla mobil listrik ev' },
		Suggestion{ ticker: 'BRK-B', name: 'Berkshire Hathaway', keywords: 'berkshire hathaway buffett brk.b brk-b' },
		Suggestion{ ticker: 'AVGO', name: 'Broadcom', keywords: 'broadcom avgo chip' },
		Suggestion{ ticker: 'LLY', name: 'Eli Lilly', keywords: 'eli lilly lly farmasi obat' },
		Suggestion{ ticker: 'JPM', name: 'JPMorgan Chase', keywords: 'jpmorgan chase bank jpm' },
		Suggestion{ ticker: 'BAC', name: 'Bank of America', keywords: 'bank of america bac boa' },
		Suggestion{ ticker: 'WFC', name: 'Wells Fargo', keywords: 'wells fargo bank wfc' },
		Suggestion{ ticker: 'GS', name: 'Goldman Sachs', keywords: 'goldman sachs bank investasi' },
		Suggestion{ ticker: 'V', name: 'Visa', keywords: 'visa kartu pembayaran' },
		Suggestion{ ticker: 'MA', name: 'Mastercard', keywords: 'mastercard kartu pembayaran' },
		Suggestion{ ticker: 'AXP', name: 'American Express', keywords: 'american express amex axp' },
		Suggestion{ ticker: 'UNH', name: 'UnitedHealth', keywords: 'unitedhealth unh asuransi kesehatan' },
		Suggestion{ ticker: 'XOM', name: 'Exxon Mobil', keywords: 'exxon mobil xom minyak energi' },
		Suggestion{ ticker: 'CVX', name: 'Chevron', keywords: 'chevron cvx minyak energi' },
		Suggestion{ ticker: 'HD', name: 'Home Depot', keywords: 'home depot hd ritel perkakas' },
		Suggestion{ ticker: 'WMT', name: 'Walmart', keywords: 'walmart wmt ritel supermarket' },
		Suggestion{ ticker: 'COST', name: 'Costco', keywords: 'costco cost grosir ritel' },
		Suggestion{ ticker: 'PG', name: 'Procter & Gamble', keywords: 'procter gamble pg sabun konsumen' },
		Suggestion{ ticker: 'JNJ', name: 'Johnson & Johnson', keywords: 'johnson & johnson jnj farmasi' },
		Suggestion{ ticker: 'KO', name: 'Coca-Cola', keywords: 'coca cola coke ko minuman' },
		Suggestion{ ticker: 'PEP', name: 'PepsiCo', keywords: 'pepsico pepsi pep minuman makanan' },
		Suggestion{ ticker: 'MCD', name: "McDonald's", keywords: 'mcdonalds mcd restoran burger' },
		Suggestion{ ticker: 'NFLX', name: 'Netflix', keywords: 'netflix nflx streaming film' },
		Suggestion{ ticker: 'DIS', name: 'Walt Disney', keywords: 'disney walt dis hiburan film' },
		Suggestion{ ticker: 'ADBE', name: 'Adobe', keywords: 'adobe adbe photoshop perangkat lunak' },
		Suggestion{ ticker: 'CRM', name: 'Salesforce', keywords: 'salesforce crm perangkat lunak' },
		Suggestion{ ticker: 'CSCO', name: 'Cisco', keywords: 'cisco csco jaringan' },
		Suggestion{ ticker: 'ORCL', name: 'Oracle', keywords: 'oracle orcl basis data perangkat lunak' },
		Suggestion{ ticker: 'AMD', name: 'AMD', keywords: 'amd advanced micro devices chip prosesor' },
		Suggestion{ ticker: 'INTC', name: 'Intel', keywords: 'intel intc chip prosesor komputer' },
		Suggestion{ ticker: 'QCOM', name: 'Qualcomm', keywords: 'qualcomm qcom chip ponsel' },
		Suggestion{ ticker: 'TXN', name: 'Texas Instruments', keywords: 'texas instruments txn chip' },
		Suggestion{ ticker: 'PLTR', name: 'Palantir', keywords: 'palantir pltr data ai perangkat lunak' },
		Suggestion{ ticker: 'HON', name: 'Honeywell', keywords: 'honeywell hon industri' },
		Suggestion{ ticker: 'LIN', name: 'Linde', keywords: 'linde lin gas industri' },
		Suggestion{ ticker: 'CAT', name: 'Caterpillar', keywords: 'caterpillar cat alat berat konstruksi' },
		Suggestion{ ticker: 'BA', name: 'Boeing', keywords: 'boeing ba pesawat antariksa' },
		Suggestion{ ticker: 'GE', name: 'GE Aerospace', keywords: 'general electric ge aerospace mesin jet' },
		Suggestion{ ticker: 'F', name: 'Ford Motor', keywords: 'ford mobil f motor otomotif' },
		Suggestion{ ticker: 'GM', name: 'General Motors', keywords: 'general motors gm mobil otomotif' },
		Suggestion{ ticker: 'UBER', name: 'Uber', keywords: 'uber ojek online transportasi' },
		Suggestion{ ticker: 'ABNB', name: 'Airbnb', keywords: 'airbnb abnb penginapan travel' },
		Suggestion{ ticker: 'SHOP', name: 'Shopify', keywords: 'shopify shop dagangonline e-commerce' },
		Suggestion{ ticker: 'SPOT', name: 'Spotify', keywords: 'spotify spot musik streaming' },
		Suggestion{ ticker: 'PYPL', name: 'PayPal', keywords: 'paypal pypl pembayaran online' },
		Suggestion{ ticker: 'COIN', name: 'Coinbase', keywords: 'coinbase coin kripto exchange' },
		Suggestion{ ticker: 'MSTR', name: 'MicroStrategy (Strategy)', keywords: 'microstrategy strategy mstr bitcoin' },
		Suggestion{ ticker: 'EURUSD=X', name: 'Euro vs Dolar AS', keywords: 'eurusd euro forex dolar' },
		Suggestion{ ticker: 'GBPUSD=X', name: 'Pound vs Dolar AS', keywords: 'gbpusd pound sterling forex dolar' },
		Suggestion{ ticker: 'USDJPY=X', name: 'Dolar AS vs Yen', keywords: 'usdjpy yen forex dolar jepang' },
		Suggestion{ ticker: 'BTC-USD', name: 'Bitcoin (Yahoo)', keywords: 'bitcoin btc yahoo dolar' },
		Suggestion{ ticker: 'ETH-USD', name: 'Ethereum (Yahoo)', keywords: 'ethereum eth yahoo dolar' },
	]
}
