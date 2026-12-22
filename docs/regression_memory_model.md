# Memory model regression — 2026-12-21 to 2026-12-22

## Scope and provenance

The project owner ran all eight tests on EDA Playground with Synopsys VCS X-2025.06-SP1_Full64 after uploading the memory-model revision [4a060b1](https://github.com/tank343/AHB2APB_Verification/commit/4a060b161bda86c1dc89bacb8b54186bf83ac439). These are observed results from the supplied simulation logs, not independently reproduced runs or a byte-for-byte verification of the uploaded EDA Playground sources. Explicit random seeds were not captured. The original pre-memory-model regression remains in [regression_baseline.md](regression_baseline.md).

## Results

| # | Test class | Total | Pass | Fail | Writes | Reads | Expected ERROR | Readbacks | Reference failures | Sim time (units) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | `back_to_back_transfer_seq_test` | 15 | 15 | 0 | 8 | 7 | 0 | 0 | 0 | 1430 |
| 2 | `back_to_back_write_seq_test` | 30 | 30 | 0 | 15 | 15 | 0 | 15 | 0 | 2550 |
| 3 | `normal_burst_seq_test` | 148 | 148 | 0 | 60 | 88 | 0 | 0 | 0 | 11410 |
| 4 | `burst_seq_w_reset_test` | 266 | 266 | 0 | 119 | 147 | 0 | 0 | 0 | 21570 |
| 5 | `burst_seq_w_busy_in_read_trans` | 176 | 176 | 0 | 0 | 176 | 0 | 0 | 0 | 17750 |
| 6 | `burst_seq_w_busy_in_read_write_trans` | 148 | 148 | 0 | 60 | 88 | 0 | 0 | 0 | 16890 |
| 7 | `error_injection_seq_test` | 95 | 95 | 0 | 28 | 33 | 34 | 0 | 0 | 6910 |
| 8 | `mixed_seq_test` | 625 | 625 | 0 | 221 | 342 | 62 | 15 | 0 | 48990 |
| **Total** | **8/8 observed PASS** | **1503** | **1503** | **0** | **511** | **896** | **96** | **30** | **0** | — |

Readbacks are a subset of reads. The 96 expected ERROR responses are successful checker results, not test failures. No assertion failure, timeout or scoreboard mismatch was found in the provided successful-run logs. Six implicit-clock SVA warnings remain in the supplied full compile logs; some logs are excerpts. Simulation times are in the existing unspecified time units.

## Observed functional coverage (% per test, not merged)

| Test | SB AHB | SB APB | MON AHB | MON RST | MON HREADY |
|---|---:|---:|---:|---:|---:|
| 1 | 80.00 | 91.67 | 45.45 | 16.67 | 66.67 |
| 2 | 70.00 | 83.33 | 45.45 | 16.67 | 66.67 |
| 3 | 90.00 | 91.67 | 68.18 | 25.00 | 83.33 |
| 4 | 90.00 | 91.67 | 68.18 | 25.00 | 83.33 |
| 5 | 70.00 | 66.67 | 96.97 | 33.33 | 95.83 |
| 6 | 90.00 | 91.67 | 96.97 | 33.33 | 95.83 |
| 7 | 90.00 | 88.89 | 68.18 | 25.00 | 83.33 |
| 8 | 90.00 | 91.67 | 100.00 | 33.33 | 95.83 |

Only Test 2's scores changed relative to the previous observed baseline (SB AHB: 80.00% → 70.00%; SB APB: 91.67% → 83.33%). All 15 written values were above 0xFFFF; readbacks now reproduce those values rather than random peripheral data, so the low read-data bin is unhit. This is a stimulus coverage hole, not a detected functional failure. The monitor coverage is unchanged. No merged coverage or RTL code coverage was measured.

## Cross-checks

- Test 2: all 15 write/read address-value pairs matched, including all three slaves (6, 4 and 5 pairs respectively). The directed count checks passed.
- Test 3: 60 writes and 88 reads, including all eight burst encodings.
- Test 4: nine generated/driven reset commands; 266 completions. The difference between 274 normal generated beats and 266 completions is consistent with eight reset-aborted beats, not independently accounted for by a checker.
- Tests 5 and 6: 303 and 289 requested BUSY cycles respectively; observed APB setup-to-access cover matches equal the completed mapped transfers.
- Test 7: 34 expected ERROR responses and 61 mapped completions.
- Test 8: 563 mapped completions, 62 expected ERROR responses, 5 reset commands, 180 requested BUSY cycles, 15 successful readbacks. All 18 existing cover properties have a nonzero match count.

## Next verification priorities

1. Strengthen transaction accounting: count issued/accepted/completed/aborted requests, reject unexpected APB transactions, synchronize reset epochs and add finite watchdog plus unified assertion/scoreboard verdict.
2. Add directed memory cases: write-read, overwrite, unwritten addresses, reset followed by read of a previously written word, and full-width data patterns. The reset runs do not specifically prove memory clearing across reset.
3. Audit assertions. The ERROR cover uses `$rose(Hresp)`, which misses consecutive ERROR beats (Test 7: 4 matches for 34 expected errors; Test 8: 10 for 62). Check every error beat and its two-cycle response; verify APB inactivity for rejected addresses. Fix the implicit-clock SVA warnings and specify simulation timescale.
4. Improve coverage: sample only valid phases, target read/write data bins and reset/error scenarios, add meaningful crosses, run explicit seeds and merge functional and RTL code coverage.

All eight owner-provided successful runs pass; this is not protocol-compliance sign-off. The DUT remains a single-clock fixed-latency 32-bit APB subset.
