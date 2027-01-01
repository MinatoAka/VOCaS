# VOCaS — Vlang Open Crypto and Stock

Research port of [NewChronos](https://github.com/MinatoAka/NewChronos)
(Go) to V, using the [v-tui](https://github.com/MinatoAka/v-tui)
framework for its terminal UI. The goal is investigation, not a
product launch: find out how far V can be pushed on a real-world
application — data fetching, indicator math, config/cache, and a
full TUI — and document what works, what breaks, and what is missing.

The Go implementation at `/root/NewChronos` is the **oracle**: it is
not modified by this port. Parity is proven with fixtures and live
comparisons against the Go binary, never by eyeballing.

## Deliberate deviation: no DoH

The Go source client resolves hosts via DNS-over-HTTPS
(`internal/source/client.go`). VOCaS intentionally skips that: it
uses V's `net.http` default resolver. Everything else in the data
layer (endpoints, response shapes, validation, dedup) is ported.

## Phases

- [x] **P0** — CLI `--plain` slice: fetch daily candles (Indodax),
  compute SMA/EMA/cross, print a plain report; compare with the Go
  oracle for the same symbol/session. (Full Go report format —
  chart/S&R/seasonality sections — belongs to P1/P3, see below.)
- [x] **P1** — All markets: Indodax USDT pairs, IDX and US stocks via
  Yahoo Finance; config + cache parity. (Built-in profile defaults
  ported from `internal/config`; loading a user `config.json` and
  the Go cache file format are not yet ported — VOCaS uses its own
  cache files under `~/.cache/vocas/`.)
- [x] **P2** — TUI with v-tui: chart, tabs, sidebar, command palette.
  (Deliberately not a visual clone of the Go TUI — modern layout
  with focus ring, animated chart reveal, toast, and palette.)
- [x] **P3** — Report completeness (S&R weekly, seasonality),
  toasts/modal polish, findings write-up.

## Research log

Findings are recorded here as phases complete (V/toolchain pain
points, `term.ui` limits, build times, binary sizes on Termux).

- 2026-12-31 — workspace created; calculation semantics ported from
  `chronos-calc/v2` (`SMA` last-period mean, EMA seeded with the SMA
  of the first `period` values then `k = 2/(period+1)` recurrence,
  cross = strict close-vs-EMA sign change on the latest bar).
  Default profile (all markets): SMA 20/50/200, EMA 20/50.
- 2027-01-02 — **P3 parity**: S&R + seasonality ported from
  chronos-calc (weekly aggregation, swing clustering, monthly
  returns). BTC SR levels/touches match the Go oracle exactly
  (R1 1196216000 2x, R2 1290198000 1x, S1 781689000 2x);
  seasonality matches to display rounding (three values sit on
  .x5 boundaries: Go prints half-even, V half-away). Correction
  (2027-01-02): BBCA S1/S2 touches match the oracle exactly
  (both 1x) — an earlier version of this entry wrongly claimed
  oracle 2x from a misread summary; an independent Python replica
  over both caches reproduces the VOCaS levels/counts. Remaining
  deviations: BTC header tol prints profile default 2.0% vs
  oracle user-config override 1.0%, and the library's 365-candle
  seasonality minimum is not enforced (segment rules still guard).
- 2027-01-02 — **P2 TUI live** (`--tui`): tmux capture at 100×30
  shows header, market tabs, eased chart reveal in progress,
  sparkline, SMA/EMA/cross stats, sidebar (profile + sysinfo:
  OS/RAM/CPU/uptime from `/proc`), with palette (Ctrl+P: refresh
  via `spawn_task`, theme toggle, about toast) and toast wired
  in code and unit-tested. Known cosmetic issue: at 30 rows the
  footer help row is clipped by content height.
- 2027-01-02 — **P1 parity vs Go oracle**: BBCA.JK via Yahoo
  matches the Go plain report exactly (market closed since oracle
  run): SMA20 5943.75 vs Go 5.944, EMA20 5891.04 vs 5.891, EMA50
  5802.22 vs 5.802, Bullish, no fresh cross, last close 6050.
  BTC/USDT via Indodax also live (1856 candles). Yahoo findings:
  the chart endpoint answers HTTP 429 from this network until a
  session cookie is primed from `finance.yahoo.com` (verified
  with curl; Go oracle gets this from its browser transport) —
  VOCaS primes cookies the same way via `Set-Cookie` extraction.
  Adjclose scaling, gmtoffset dates, query1→query2 fallback, and
  profile routing (ParseFor) ported from the Go sources.
- 2027-01-02 — Fork-V API deltas found while porting P1 (all
  compile-verified hard errors, not warnings): `if x := f(); cond`
  init syntax is unsupported (restructure to plain assignment);
  `u8.ascii_chr()` does not exist (iterate runes instead);
  `string.parse_i64()` / `string.dir()` do not exist (use
  `i64(s.int())` / `os.dir(path)`); `os.mkdir_all` takes an
  explicit `MkdirParams`; `string.last_index` returns `?int`.
  `Time` has `year/month/day` fields and `local_to_utc()`, no
  `utc()`/`ymd()`. `v vet` alone does **not** surface the parse
  error — only `v fmt`/compile does.
- 2027-01-01 — **P0 parity vs Go oracle (BTC/IDR, same-day runs)**:
  1856 candles (2021-12-03..2027-01-01) both sides; SMA20/50/200 and
  EMA20/50 agree to within the intraday drift of the still-running
  last candle — deltas equal Δclose/period (SMA) and Δclose·k (EMA)
  to the rupiah, trend Bearish both, cross golden 2 bars ago both.
  V findings: struct attributes are `@[json: 'Field']` (backtick
  form is a hard error); `time.Time` has no `utc()`/`ymd()` (use
  fields + `local_to_utc()`); json2 lenient mode decodes the
  string-or-number Volume into `f64`; cold Termux compile of the
  test binary took ~240 s comptime (detached build required).
