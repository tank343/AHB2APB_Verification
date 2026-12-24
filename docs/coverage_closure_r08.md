# R08 — Stimulus and constraint improvements (coverage-first)

**Status: implemented; observed T01–T08 regression and both R02 fault injections meet expectations (10/10 runs), December 24, 2026.** Directed boundary and multi-seed constraint validation are still open (T10/T11/T21); this is not full R08 or project coverage sign-off. The previous observed R02 baseline is preserved at [`051f1da`](https://github.com/tank343/AHB2APB_Verification/commit/051f1da00c60a161245eaccd0d5819dbb88fbada).

## Changed SystemVerilog files

| File | Change |
|---|---|
| [ahb_trans_item.sv](../tb/agents/ahb/ahb_trans_item.sv) | Range weights, unmapped regions, legal burst length and start address, BUSY legality and distribution |
| [ahb_generator.sv](../tb/agents/ahb/ahb_generator.sv) | Preserve planned INCR length across SEQ beats; suppress explicit BUSY between independent SINGLE transfers; add intent histograms |
| [environment.sv](../tb/env/environment.sv) | Print R08 diagnostics before the existing R02 report |

RTL, interfaces, Driver, Monitor, Scoreboard, SVA and all eight test classes remain unchanged. No new randomization calls are introduced; changed constraints deliberately change random results. The existing R02 scoreboard/verdict and mailbox structure are retained.

## Constraint decisions

1. **HWDATA:** the previous `:= 50` assigns weight 50 to every individual word in each of two ranges. Purely from those range cardinalities, LOW had probability 1/65536, not 1/2. Use `:/ 50` for each whole range (50:50 intended weights for unconstrained data). T01 explicitly constrains HWDATA to LOW; it is not expected to exercise HIGH. The generated READ HWDATA is not counted as useful WRITE data.
2. **BUSY:** the old `0 := 95, [1:10] := 5` gives aggregate nonzero weight 50 versus zero weight 95 (~34.48% conditional on an eligible beat). For coverage, preserve approximately this effective density rather than reducing it to 5%: `0 := 65, [1:10] :/ 35`. Only valid, non-reset SEQ of a non-SINGLE burst with BUSY enabled can request 1–10 cycles. SINGLE cannot contain BUSY or SEQ. The existing back-to-back SINGLE API remains callable, but a BUSY-enable request is explicitly suppressed (all eight existing regression uses already disable BUSY for that helper).
3. **Addresses:** mapped slave region weights are 33/33/34 by range. Injected errors use both `0000_0000–7FFF_FFFF` and `8C00_0000–FFFF_FFFF` with intended weights 50:50, instead of only `8C00_0000–8FFF_FFFF`. All addresses remain word aligned. Weights are not guaranteed exact observed ratios: inline constraints, burst-correlated addresses and finite samples affect distributions.
4. **Burst length:** valid SINGLE=1; INCR=1–16 (TB limit); WRAP/INCR4=4; WRAP/INCR8=8; WRAP/INCR16=16. For incrementing bursts check `offset + 4*length <= 1024` on NONSEQ only. WRAP windows (16, 32, 64 bytes) divide 1 KiB, so aligned starts inside any wrap window are legal without this linear bound. Fixed burst generators already produce the correct number of beats; the constraint now agrees with that number. The INCR generator preserves its first chosen length in every SEQ item.
5. **Reset:** its original probability is unchanged. Suppress BUSY cycles on a reset command; the Driver executes reset instead of driving its nominal transfer. R04 still needs cross-interface commit/abort ownership.

Example: INCR4 starting at `8000_03F0` is legal (last word `8000_03FC`). Starting at `8000_03F4` would cross the 1 KiB boundary and is excluded. WRAP4 starting at `8000_03FC` legally produces `03FC,03F0,03F4,03F8` in the same window. The existing WRAP address calculation is unchanged.

## New diagnostic output

Each summary measures generator intent for valid beats (including intended unmapped beats and subsequently aborted beats), not actual functional coverage:

- `[R08_DATA]`: WRITE data LOW/HIGH and READ count.
- `[R08_ADDR]`: counts by three mapped slave regions and two unmapped ranges.
- `[R08_BURST]`: counts accepted-as-stimulus NONSEQ **starts**, by HBURST; not total beat counts or proven completed bursts.
- `[R08_BUSY]`: eligible beats, beats selecting at least one BUSY cycle, total requested BUSY cycles.
- `[R08_BUSY_LEN]`: histogram of requested BUSY length 0–10 on eligible beats.

At an ordinary drained report, `write_low + write_high + reads == generated_valid`; address region counts sum to `generated_valid`. Histogram counts sum to eligible; lengths 1–10 sum to selected; sum(length * count) equals requested cycles for these legal generated sequences. Compare requested count with R01 Driver/Monitor actual BUSY. The readback/mapped-WRITE checker counts refer to completed mapped transfers, so they need not equal stimulus-intent counts.

## Validation on EDA Playground

Replace the three changed complete source files, leave the remainder untouched and keep assertions enabled. Run the existing T01–T08 with **`-sverilog +define+TEST_NAME=<class>`**. Remove driver mutation flags for positive regression. Start with T02 (15 WRITE plus 15 READ, exactly 30 completed and 15 readbacks), then T01 (15 valid, 8 WRITE intentionally LOW), T03 (bursts), T07 (both invalid regions), T05/T06 (BUSY), T04/T08 (reset and mixed). Random tests need not reproduce the old R02 counts: verify ledger reconciliation rather than comparing counts to an earlier seed.

Acceptance for each successful ordinary run: R02 PASS, zero mismatch/orphan/event errors and pending entries, final TEST PASSED, no runtime assertion errors or timeout. Check diagnostic sums above. Across random runs expect both LOW and HIGH, both invalid regions and nonzero BUSY; use multiple explicitly recorded seeds for meaningful distribution evidence. A single short sample may miss a class. Preserve the earlier coverage report for comparison: max per-test SB_AHB 90%, SB_APB 91.67%, MON_AHB 100%, MON_RST 33.33%, MON_HREADY 95.83%. These are not merged percentages.

Re-run R02 driver mutation checks separately with `-sverilog +define+TEST_NAME=back_to_back_transfer_seq_test +define+R02_FAULT_ADDR` and `-sverilog +define+TEST_NAME=back_to_back_transfer_seq_test +define+R02_FAULT_WDATA`. The first valid WRITE now may have a different random address/data. Require exactly the intended mismatch and final FAIL. The historic labels T09/T10 for these two mutation runs are referred to as FI_ADDR/FI_WDATA to avoid colliding with the planned T09/T10 directed test classes in the specification workbook.

Static review included delimiter/block checks and a Python enumeration of the mathematical address policy on first/last 1 KiB pages of all five address regions, covering all aligned offsets and legal planned lengths: 57,430 legal sequences passed alignment, region and page invariants; 1,450 crossing increment starts excluded. This is an independent mathematical sanity check, **not** SystemVerilog compilation, randomization or simulation. VCS is not available in the editing environment.

## Observed VCS regression (December 24, 2026)

Owner-provided EDA Playground logs, Synopsys VCS X-2025.06-SP1 Full64, associated with R08 HDL revision [`84c71ca`](https://github.com/tank343/AHB2APB_Verification/commit/84c71ca2c395262bd3d47928fb4e6d4d905a9649). Eight complete positive logs show the selected test class, R08 reports and final verdict; two negative summary excerpts show the intended single mismatch. The user ran the tests; the editing environment did not run VCS. Exact uploaded source hashes and explicit random seeds were not recorded.

| Test | Class | Accepted | Completed | OKAY/APB access | Expected ERROR | Reset abort | BUSY cycles | Result |
|---|---|---:|---:|---:|---:|---:|---:|---|
| T01 | back_to_back_transfer_seq_test | 15 | 15 | 15 | 0 | 0 | 0 | PASS |
| T02 | back_to_back_write_seq_test | 30 | 30 | 30 | 0 | 0 | 0 | PASS |
| T03 | normal_burst_seq_test | 120 | 120 | 120 | 0 | 0 | 0 | PASS |
| T04 | burst_seq_w_reset_test | 328 | 325 | 325 | 0 | 3 | 0 | PASS |
| T05 | burst_seq_w_busy_in_read_trans | 198 | 198 | 198 | 0 | 0 | 358 | PASS |
| T06 | burst_seq_w_busy_in_read_write_trans | 120 | 120 | 120 | 0 | 0 | 196 | PASS |
| T07 | error_injection_seq_test | 70 | 70 | 49 | 21 | 0 | 0 | PASS |
| T08 | mixed_seq_test | 693 | 688 | 598 | 90 | 5 | 141 | PASS |
| **Total** | | **1574** | **1566** | **1455** | **111** | **8** | **695** | **8/8 PASS** |

Across the eight positive logs, R02 reports PASS with zero address/write/response mismatches, unexpected accepts, orphan terminal events, event errors, expected/event FIFO or inflight entries. Each test reports zero end-of-test monitor pending, discarded completions and AHB/APB/generator mailbox items; max outstanding = 1. All 1566 legacy-scoreboard checks passed, 549 mapped WRITE checks, 906 reference READ checks, including 30 readbacks, zero reference failures. All positive logs show no runtime assertion failure or timeout; the six known implicit-clock SVA warnings remain. Nine reset events were reported, eight pending AHB beats aborted.

### R08 generator-intent distribution

| Diagnostic | Aggregated result |
|---|---|
| Total generated items | 1789 = 1574 valid + 206 idle + 9 reset commands |
| Valid WRITE data | LOW 308, HIGH 312 (49.68% / 50.32% of 620 generated writes) |
| Valid READ intent | 954 |
| Mapped address by slave | 536 / 386 / 541 (1463 intended mapped beats, includes eight aborts) |
| Unmapped address | LOW 51 / HIGH 60 (45.95% / 54.05%) |
| BUSY selection | 132 / 365 eligible = 36.16% |
| BUSY length 0–10 histogram | 233, 3, 21, 21, 12, 17, 13, 14, 12, 8, 11 |
| BUSY cycles | 695 requested = 695 driven = 695 observed |

Histogram sum is 365; nonzero counts sum to 132; weighted sum is 695. All legal nonzero BUSY lengths are seen. These are generator-intent diagnostics, not bus coverage; burst correlations and inline constraints affect distributions. T04 reports 4 reset events and 3 aborts, T08 reports 5 events and 5 aborts. No evidence here closes R04's APB commit-before-AHB-abort corner cases.

### Functional coverage (existing definitions, per test)

| Test | SB_AHB | SB_APB | MON_AHB | MON_AHB_RST | MON_AHB_HREADY |
|---|---:|---:|---:|---:|---:|
| T01 | 80.00% | 91.67% | 45.45% | 16.67% | 66.67% |
| T02 | 90.00% | 100.00% | 45.45% | 16.67% | 66.67% |
| T03 | 100.00% | 97.22% | 68.18% | 25.00% | 83.33% |
| T04 | 100.00% | 100.00% | 68.18% | 25.00% | 83.33% |
| T05 | 70.00% | 66.67% | 96.97% | 33.33% | 95.83% |
| T06 | 100.00% | 97.22% | 96.97% | 33.33% | 95.83% |
| T07 | 100.00% | 97.22% | 68.18% | 25.00% | 83.33% |
| T08 | 100.00% | 100.00% | 100.00% | 33.33% | 95.83% |
| **R08 per-test max** | **100.00%** | **100.00%** | **100.00%** | **33.33%** | **95.83%** |
| R02 per-test max | 90.00% | 91.67% | 100.00% | 33.33% | 95.83% |

The reset group is sampled only when both ready signals are high, but the DUT drives HREADYOUT low during reset; sampling also uses a current HTRANS variable cleared at reset. More random traffic alone cannot close these reset bins. Audit actual reset events and legal coverage definitions in R09. HREADY bin closure requires per-bin evidence and phase-correct sampling. The existing ERROR cover property reports only 4 matches for 21 ERROR completions in T07 and 10 for 90 in T08. Audit per-transaction two-cycle ERROR coverage in R07; these match counts do not by themselves prove a DUT error. No percentages above are merged functional or code coverage.

### R02 fault-injection revalidation

| Scenario | Legacy scoreboard | Address mismatch | Write mismatch | Other R02 errors | R02/overall verdict | Expected outcome |
|---|---|---:|---:|---:|---|---|
| FI_ADDR | 15/15 PASS | 1 | 0 | 0 | FAIL | Met |
| FI_WDATA | 15/15 PASS | 0 | 1 | 0 | FAIL | Met |

Both excerpts report 15 expected/accepted/completed beats, 8 checked writes, 15 response checks, no pending FIFO/inflight entries, no reference mismatch, and the expected final `TEST FAILED!!!`. The legacy AHB-to-APB comparison follows the corrupted stimulus; independent Generator intent detects it. These two negative runs are excluded from the positive counts and coverage table. They do not implement new directed tests T09/T10.

**Regression status: 10/10 observed outcomes met; R08 directed/seed coverage evidence still pending.**

## Remaining work

- R08 verification: eight positive runs and both negative runs observed as expected; histogram review complete for these runs. Directed boundary/varied seeds (planned T10/T11/T21) remain open.
- R07: exact per-beat two-cycle ERROR assertions and explicit-clock reset guards.
- R09: event-based covergroups, legal crosses, separate valid WRITE/READ sampling, error and reset coverage.
- R10: directed patterns, boundaries, burst, BUSY, turnaround and later reset tests.
- R03–R06: APB ownership, reset epoch, unified verdict and expanded negative regression; still required before final sign-off.
- R11: merged functional/code coverage, per-bin closure and reviewed exclusions. No RTL feature expansion or claimed 100% coverage in R08.
