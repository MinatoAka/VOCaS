<div align="center">

# VOCaS — Vlang Open Crypto and Stock

**A research port of [NewChronos](https://github.com/MinatoAka/NewChronos)
from Go to V, built on the [v-tui](https://github.com/MinatoAka/v-tui)
framework — a real-project case study of how far V can go.**

<p>
  <a href="https://github.com/MinatoAka/VOCaS/actions/workflows/ci.yml"><img src="https://github.com/MinatoAka/VOCaS/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/MinatoAka/VOCaS" alt="License: MIT"></a>
  <a href="https://github.com/MinatoAka/VOCaS/releases"><img src="https://img.shields.io/github/v/release/MinatoAka/VOCaS" alt="Version"></a>
  <img src="https://img.shields.io/badge/language-V-5d87bf" alt="Language: V">
  <img src="https://img.shields.io/badge/platform-Linux%20%7C%20Termux-lightgrey" alt="Platform">
  <a href="https://saweria.co/AKaAturDompet"><img src="https://img.shields.io/badge/Support-Saweria-orange" alt="Support via Saweria"></a>
</p>

</div>

VOCaS maps one crypto symbol (Indodax, IDR/USDT) or one stock
(IDX/US/universal Yahoo tickers) in a single view: price chart,
SMA/EMA and crosses, weekly support/resistance, and monthly
seasonality — the same feature set as the Go original, reimplemented
in V to probe the language and to document v-tui in a real
application instead of a toy demo.

> **Research status.** VOCaS is an investigation vehicle, not a
> production replacement for NewChronos. The Go implementation
> remains the reference oracle; every number VOCaS prints is
> verified against it (see *Parity* below). Deliberate deviations
> are listed under *Limitations*.

## Built on v-tui — a real-world implementation

VOCaS exists to prove [v-tui](https://github.com/MinatoAka/v-tui)
outside toy demos: it is a complete rewrite of the Go terminal app
[NewChronos](https://github.com/MinatoAka/NewChronos) in V, using
v-tui as its only TUI layer. Framework pieces in daily use here:

| v-tui feature | Where in VOCaS |
|---------------|----------------|
| App facade (`new_app`, `on_key`/`on_tick`/`on_resize`, `auto_focus`, `focus_ring`, `text_select`) | `tui.v` (`run_tui`, `build_tree`) |
| Multi-series chart + sparkline | main chart (● close + EMA braille lines), sidebar sparklines |
| Tabs, command palette, toast, help bar | market tabs, Ctrl+P palette, notifications, footer hints |
| Theme (dark/light) | `config.json` theme + palette toggle |
| Async `Task` refresh | background candle fetch, polled in `tui_tick` |
| Cell-diff renderer + grapheme-aware text | everything, via the App |

If you are evaluating v-tui for a real project, start here: the
*Parity* section below documents how VOCaS's output was verified
against the Go original, and this repo's history is a worked
example of the framework's Stable API in production-shaped code.

## Quick start

Build V from source first (there is no usable `v` package on
Termux; see [vlang.org/install](https://vlang.org/install)), then
install the v-tui library and build VOCaS:

```bash
v install --git https://github.com/MinatoAka/v-tui
v -cc clang -d use_bundled_libgc -o vocas .   # Termux/proot machines

./vocas BTC --plain          # crypto report (Indodax)
./vocas BBCA.JK --plain      # IDX stock (Yahoo Finance)
./vocas 'BTC/USDT' --plain   # USDT pair
./vocas BBCA.JK --config ./config.json --plain  # NewChronos-compatible user config
./vocas BTC --tui            # interactive TUI (Ctrl+P: command palette)
```

On this machine the explicit `-cc clang -d use_bundled_libgc` flags
are needed because the locally built V has no bundled `libgc.a`;
adjust to your V installation otherwise. `./vocas` opens the TUI
directly (candles load in the background); `--plain` prints the
text report instead. `--idx` / `--us` / `--crypto` select the
active market for bare tickers (e.g. `./vocas --idx TLKM --plain`). A default
`config.json` (NewChronos defaults) ships in the repo root and is
loaded automatically when present; edit it or pass `--config PATH`
for your own copy.

In the TUI: Tab cycles focus, Ctrl+P opens the command palette
(refresh data in the background, toggle light/dark theme), Q or
Esc quits, and text selection/hyperlinks work throughout.

## What is implemented

| Phase | Scope |
|-------|-------|
| P0 | Plain CLI slice: Indodax daily candles, SMA/EMA/cross |
| P1 | All markets (Indodax USDT, Yahoo IDX/US/universal), profiles, on-disk cache |
| P2 | TUI on v-tui: animated chart, tabs, sidebar sysinfo, command palette, toast |
| P3 | Weekly S&R and monthly seasonality in the plain report |

## Architecture

| File | Role (mirrors the Go oracle's layering) |
|------|------------------------------------------|
| `fetch.v` | Indodax client (`history_v2` daily candles, validation, dedup) |
| `yahoo.v` | Yahoo Finance client (adjclose scaling, exchange-tz dates, cookie priming) |
| `market.v` | Symbol parsing/routing (`ParseFor` semantics: suffixes win over the active market) |
| `calc.v` | Indicator core ported from `chronos-calc`: SMA, EMA (SMA-seeded), trend, cross |
| `sr.v` | Weekly aggregation, swing clustering, support/resistance |
| `season.v` | Monthly-return seasonality statistics |
| `profile.v` | Built-in profile defaults (SMA 20/50/200, EMA 20/50, tolerances, cache TTL) |
| `cache.v` | `~/.cache/vocas/` candle cache with per-profile TTL |
| `main.v` | CLI entry point and plain report |
| `tui.v` | v-tui frontend: chart, tabs, sidebar, palette, toast, async refresh |

## Parity, verified against the Go oracle

Same-day live runs of both binaries agree on the numbers that
matter (differences are intraday drift on the still-running last
candle, and display rounding on exact .x5 boundaries):

- **BBCA.JK** (market closed, data frozen): SMA20 5943.75, EMA20
  5891.04, EMA50 5802.22, trend Bullish, no fresh cross, last close
  6050 — identical to the Go report to its printed precision.
  S&R levels R1 6200 / R2 6343 / S1 5940 / S2 5726 with matching
  touch counts (1x each).
- **BTC/IDR**: 1856 candles over the same range; SMA/EMA deltas
  between the two runs equal Δclose/period and Δclose·k exactly;
  cross golden 2 bars ago in both. S&R levels and touches match
  exactly (R1 1196216000 2x, R2 1290198000 1x, S1 781689000 2x).

15 unit tests cover parsing, profiles, calculation seeds/crosses,
weekly aggregation, swing clustering, seasonality statistics, and
the TUI scene shape.

## Limitations and deliberate deviations

- **No DoH.** The Go client resolves via DNS-over-HTTPS; VOCaS
  uses `net.http`'s default resolver by design.
- **Yahoo needs a primed session cookie.** The chart endpoint
  answers HTTP 429 from some networks until a cookie is obtained
  from `finance.yahoo.com`; VOCaS primes it the way the Go
  browser transport does.
- **User config subset.** A NewChronos-compatible `config.json`
  (cwd or `--config PATH`) overrides the built-in NewChronos
  defaults field by field (active market, theme, history window,
  profile parameters). Go-only fields (keybind overrides, cache
  path, HTTP timeout) are not yet honored.
- **Own cache format** under `~/.cache/vocas/` (not Go-compatible).
- **Display-only differences:** the TUI is intentionally a modern
  v-tui layout (compact single-line stats, one-shot chart reveal),
  not a visual clone of the Go Bubble Tea UI.
- Inherits v-tui's platform limits: Linux/Termux supported,
  Windows best-effort, macOS untested.

## Research log (selected findings)

- The Go oracle's calculation library (`chronos-calc/v2`) ports
  cleanly: SMA-seeded EMA, strict close-vs-EMA crosses, swing
  clustering by midpoint — semantics verified to the rupiah.
- This V fork differs from textbook V in several APIs (struct
  attributes are `@[json: 'Field']`; no `if x := f(); cond` init
  syntax; no `u8.ascii_chr()` / `string.parse_i64()` /
  `string.dir()`; `os.mkdir_all` takes explicit params;
  `string.last_index` returns `?int`; `time.Time` exposes
  `year/month/day` fields plus `local_to_utc()`, no `utc()`/`ymd()`;
  no `float64` alias). Each was a hard compile error, found and
  worked around.
- Cold compiles on Termux are minutes-long and memory-heavy:
  build/test locally in detached sessions, and expect occasional
  V module-cache corruption (`multi_return_*` C errors) after
  interrupted builds — purge the cache and rebuild.
- User config: a NewChronos-compatible `config.json` (cwd or
  `--config`) layers over the built-in NewChronos defaults;
  verified live — with the oracle's own config in place, VOCaS
  prints the same `tol 1.0%` header and S&R levels as the Go
  binary.
- TUI operability (2027-01-02): sidebar now lists the profile's
  symbols from config (▸ marks the active one), `N`/`B` cycle
  symbols, the Crypto/IDX/US tabs actually switch market (each
  loads its first configured symbol), and the sidebar carries
  S&R + top-3 seasonality lines — all verified by tmux capture
  (BTC → ETH via N, → BBCA via the IDX tab).
- Cross-building for native Termux from glibc proot failed at
  link time both ways tried (2027-01-02): `musl-gcc` pulls glibc
  `libgcc.a` (`__getauxval` undefined under musl), and
  `clang --target=aarch64-linux-musl -static` lacks `crtbeginT.o`
  in this sysroot. The reliable route is building V itself inside
  Termux (Bionic clang) and compiling there — proot-produced
  binaries are glibc programs (`/lib/ld-linux-aarch64.so.1`) and
  will not exec on stock Termux. A third route also failed: V's
  `-os android -arch arm64` cross build with Termux clang links
  (`-landroid`, interpreter `/system/bin/linker64`) and even
  execs, but the console `main()` never runs (zero bytes of
  output, exit 0) because the Android target expects an app
  entry point, and it builds without GC. Build V natively in
  Termux instead.

## License

MIT — see [LICENSE](LICENSE). The Go oracle
[NewChronos](https://github.com/MinatoAka/NewChronos) is also MIT.
