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
- [ ] **P1** — All markets: Indodax USDT pairs, IDX and US stocks via
  Yahoo Finance; config + cache parity.
- [ ] **P2** — TUI with v-tui: chart, tabs, sidebar, command palette.
- [ ] **P3** — Report completeness (S&R weekly, seasonality),
  toasts/modal polish, findings write-up.

## Research log

Findings are recorded here as phases complete (V/toolchain pain
points, `term.ui` limits, build times, binary sizes on Termux).

- 2026-12-31 — workspace created; calculation semantics ported from
  `chronos-calc/v2` (`SMA` last-period mean, EMA seeded with the SMA
  of the first `period` values then `k = 2/(period+1)` recurrence,
  cross = strict close-vs-EMA sign change on the latest bar).
  Default profile (all markets): SMA 20/50/200, EMA 20/50.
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
