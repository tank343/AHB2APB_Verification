# Baseline verification results — 2026-12-20

## Scope and provenance

This baseline records the eight successful simulations supplied by the project owner from EDA Playground using Synopsys VCS X-2025.06-SP1_Full64 (December 19–20, 2026).

The HDL baseline is the source tree at [531163c](https://github.com/tank343/AHB2APB_Verification/commit/531163cb28a2e6bfe0ee18da7921101723f0a8e6), inferred from the observed logs and the source history. The subsequent explicit-clock SVA warning fix at [d35b3d9](https://github.com/tank343/AHB2APB_Verification/commit/d35b3d955dcca6a15633b515e531c8dfd6504062) was not used in those logs. Main restores the earlier assertion source to match the observed baseline. An exact hash of the manually uploaded EDA Playground files and the simulator random seeds were not captured; these are observed runs, not independently reproduced regression runs.

Assertions were enabled. The reported runs had no observed assertion failures, scoreboard mismatches or simulation timeouts. There were six known SVA warnings for the implicit clock in three `$past` reset guards. No warning was suppressed to obtain these results.

## Observed test results

| # | Test class | Scoreboard total | Pass | Fail | SB AHB | SB APB | MON AHB | MON RST | MON HREADY |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | `back_to_back_transfer_seq_test` | 15 | 15 | 0 | 80.00% | 91.67% | 45.45% | 16.67% | 66.67% |
| 2 | `back_to_back_write_seq_test` | 30 | 30 | 0 | 80.00% | 91.67% | 45.45% | 16.67% | 66.67% |
| 3 | `normal_burst_seq_test` | 148 | 148 | 0 | 90.00% | 91.67% | 68.18% | 25.00% | 83.33% |
| 4 | `burst_seq_w_reset_test` | 266 | 266 | 0 | 90.00% | 91.67% | 68.18% | 25.00% | 83.33% |
| 5 | `burst_seq_w_busy_in_read_trans` | 176 | 176 | 0 | 70.00% | 66.67% | 96.97% | 33.33% | 95.83% |
| 6 | `burst_seq_w_busy_in_read_write_trans` | 148 | 148 | 0 | 90.00% | 91.67% | 96.97% | 33.33% | 95.83% |
| 7 | `error_injection_seq_test` | 95 | 95 | 0 | 90.00% | 88.89% | 68.18% | 25.00% | 83.33% |
| 8 | `mixed_seq_test` | 625 | 625 | 0 | 90.00% | 91.67% | 100.00% | 33.33% | 95.83% |
| **Total** | **8/8 observed PASS** | **1503** | **1503** | **0** | — | — | — | — | — |

The scoreboard total includes expected ERROR responses: 1,407 mapped transactions and 96 unmapped-address responses (34 in Test 7 and 62 in Test 8). Reset commands and transactions aborted by reset are excluded from completed counts. The per-test percentages are **not merged coverage**.

## Selected cross-checks from the logs

- Normal burst: 20 sequences, 148 beats, all eight HBURST encodings observed.
- Reset: 9 injected resets, 8 in-flight beats accounted for as aborted, 174 subsequent normal beats completed.
- BUSY read: 303 requested BUSY transfers, 176 mapped read transfers completed.
- BUSY read/write: 289 requested BUSY transfers (123 write, 166 read), 148 mapped transfers completed.
- Error injection: 61 mapped completions and 34 expected ERROR responses.
- Mixed: 563 mapped completions, 62 expected ERROR responses, 180 requested BUSY transfers, 5 reset commands, 5 beats accounted for as aborted. All 18 existing cover properties had a nonzero match count.

## Reproduction

Use the repository filelist and VCS run script (see the README). For EDA Playground, compile the two entry points with the included files under their original basenames and select each test via `+define+TEST_NAME=<class>`. Keep assertions enabled. Use explicit random seeds for future regressions.

A passing scoreboard alone is not sufficient for sign-off. Inspect the generated/accepted/completed counts, ERROR and reset accounting, outstanding items, timeouts, and assertion failures. The source tree does not yet provide a unified automated pass/fail gate.

## Known limitations and improvement backlog

Priority order:

1. Implement a stateful APB memory model (write at APB ACCESS; read a defined value by address) and an independent expected-memory checker; retain a test of arbitrary peripheral read forwarding. Define reset/unwritten-address behavior.
2. Strengthen scoreboard: check direction, full HRESP, X/Z, transaction counts/ordering, no unexpected APB transfers, reset abort accounting, and a single fail status including assertions/timeouts. Add finite simulation watchdog and explicit completion.
3. Audit protocol assertions: exact two-cycle ERROR for every erroneous beat, APB inactivity on rejected addresses, correct data-phase HWDATA rules, reset state/outputs, and meaningful covers.
4. Fix functional coverage: event-based reset sampling, valid read/write data sampling, report error coverage, HBURST and length, slave/address boundaries, read/write transitions, BUSY length, reset/error interactions. Fix constraints and range distribution where necessary; validate fixed-length bursts at 1 KiB boundaries.
5. Run multiple explicit seeds, merge functional and code coverage, use directed scenarios for actual coverage holes, and document verification exclusions. Verify the explicit-clock warning fix in this stage or earlier as a separate compile-only change.

This is a regression baseline, not full AMBA protocol compliance or 100% design coverage. The DUT implements a single-clock 32-bit fixed-latency APB subset without PREADY or PSLVERR, and the baseline APB driver does not store writes for read-back.
