# R07 — Assertion and non-vacuous assertion-coverage audit

**Status: implemented; eight of eight positive VCS regression runs observed PASS on December 28, 2026. Directed held-ERROR and assertion mutation validation remain open.** Only `tb/assertions/ahb2apb_bridge_props.sv` changes in HDL. R08 observed baseline: [`fe5e8a9`](https://github.com/tank343/AHB2APB_Verification/commit/fe5e8a9804226aac8f609cf925b2840073a7f8ce), [regression evidence](coverage_closure_r08.md). No functional covergroup, stimulus, RTL, APB memory, ledger, interface, or test class changes. The checker still uses the existing `bind Bridge_Top ...` and TB hierarchy `top.in0.Hburst`; HBURST is not a DUT port. Scope: single-clock, word-aligned, single-outstanding non-posted bridge, APB2 fixed latency.

## What changed and why

| Group | Old behavior | R07 |
|---|---|---|
| 3.1–3.3 reset guards | `$past(Hresetn)` inside unclocked `disable iff` produced six VCS warnings | Asynchronously reset `checker_history_valid` to zero; set on the first active sampled clock; use as sampled antecedent guard, no `$past` in disable iff. General reset disables checks on 0/X/Z. |
| 1.0 | Accepted control could be unknown | Assert known address, write, HBURST on valid handshake. |
| 1.1.1, 1.2.1, 1.3.1, 1.3.5 | Wait check used HREADYOUT alone, no ERROR exception or HBURST wait check | Use both ready signals; for non-IDLE normal OKAY waits hold HTRANS/HADDR/HWRITE/HBURST. Allow address/control change after first ERROR. This is the current TB's wait policy, not a complete generic AHB master compliance suite. |
| 1.2.2 / 1.3.2 | BUSY required identical HADDR/HWRITE next cycle even if burst ends | Require stability when next address phase continues as BUSY/SEQ. |
| 1.2.4 / 1.2.5 / 1.3.4 | Burst prediction could retain stale context after SINGLE; cover sampled stalled cycles | Record burst kind and 1 KiB page on accepted NONSEQ; clear context for SINGLE/accepted IDLE/reset, preserve through BUSY; check next address, same kind/page and write direction on accepted SEQ/BUSY. Fixed-length exact beat counting and directed boundary/early termination tests remain outstanding. |
| 1.4.1 | Current address-phase HWRITE/HTRANS used to gate HWDATA | Use latched `data_phase_valid && data_phase_write && !hready_all`; includes a WRITE's data even when next address is READ, IDLE or BUSY. |
| 1.4.2 | Invalid requirement to hold HWDATA after BUSY address handshake | Remove that standalone assertion; stalled WRITE is covered by 1.4.1. Add actual `c_1_4_2_busy_overlaps_stalled_write`. |
| 1.6 | Trigger on rising HRESP; consecutive unmapped beats skipped | Trigger from every accepted unmapped address; next first and final ERROR cycles exact and APB idle. Reverse assertions prevent orphan ERROR; completion response checked against latched owner. Final ERROR may remain held if HREADYIN is low. |
| 2.0 / 2.1 / 2.2 / 2.2a | SETUP to ACCESS only; stable signals at ACCESS but absent predecessor check | Known onehot-or-zero PSEL, PENABLE implies selection, ACCESS must have prior SETUP, maintained controls/data, ACCESS ends next cycle. |
| 3.1–3.4 | Same-edge newly accepted AHB or APB read could exempt ownership checks | Bridge must already own request before APB activity, read data available before AHB READ completion; add matching outstanding WRITE count drained before AHB WRITE completion. These counters are not per-beat APB identity; R03/R04 still open. |
| Cover properties | Implication covers and idle/no-outstanding cycles not meaningful as per-beat evidence | Explicit sequences or Boolean event conditions; positive ownership/access/write/read events replace old idle absence covers. Cover totals change by design, not necessarily a coverage increase. |

## ERROR timing

`accept_unmapped = ahb_valid_xfr && !ahb_addr_hit`; valid transfer requires both ready signals and NONSEQ/SEQ. The decode map is 0x80000000–0x8BFFFFFF; both sides of that range are unmapped.

```systemverilog
property p_1_6_two_cycle_error_resp;
    @(posedge Bridge_Top.Hclk)
    disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
    accept_unmapped |=> (error_first && apb_idle) ##1 (error_last && apb_idle);
endproperty
```

At edge C0 accept address A. At C1 sample HRESP=01 and HREADYOUT=0. At C2 sample HRESP=01 and HREADYOUT=1, optionally accept address B. If B is also unmapped, C3/C4 repeat low/high ready even if HRESP remains 01 across C1–C4. The old edge-based cover saw only A. The new cover starts independently at C0 and C2. Reset aborts in-progress assertions; do not equate acceptance to completion across reset. If global HREADY is low during final ERROR, the bridge holds its final phase; completion coverage additionally requires HREADYIN.

## New coverage events to reconcile with R01

| Event cover label | Count meaning |
|---|---|
| c_1_6_error_accepted | Accepted unmapped beats |
| c_1_6_error_unmapped_low / high | Unmapped accepted by address range |
| c_1_6_error_first | Sampled first ERROR cycle |
| c_1_6_two_cycle_error_resp | Accepted unmapped beat followed by exact two-cycle pattern, APB idle |
| c_1_6_error_completed | Actual final ERROR with both ready signals and pending unmapped owner |
| c_1_6_consecutive_error | ERROR completion accepts next unmapped beat, followed by its exact pair |
| c_1_6_error_last_stall | Final ERROR held while global ready low, intentionally unhit if HREADYIN always high |
| c_3_1_owned_apb_access | APB ACCESS with previously accepted mapped address |
| c_3_2_owned_apb_write | APB WRITE ACCESS with outstanding write |
| c_3_3_read_data_available | Completed mapped AHB READ with prior APB data |
| c_3_4_write_committed | Completed mapped AHB WRITE with write count drained (not a complete per-beat proof) |

Other covers include cycle observations (wait stability, address alignment, APB selected SETUP/ACCESS); do not divide their match counts by simulator-reported attempts to infer functional coverage. The five functional covergroups are unchanged, their sampling/bin improvements belong to R09.

## Validation on VCS / EDA Playground

Replace **only** `ahb2apb_bridge_props.sv` with the complete updated file. Keep `-sverilog`, no `ASSERT_OFF`, no R02 fault defines for positive runs.

1. T07 `-sverilog +define+TEST_NAME=error_injection_seq_test`. Existing R08 run: 70 accepted/completed, 21 ERROR, 49 APB, 13 low and 8 high invalid, old ERROR cover 4. With the same random stimulus and no error aborts, new accepted/first/two-cycle/completed covers should each be 21 and low/high 13/8. Expect nonzero consecutive cover (17 adjacent unmapped items in displayed stimulus; prediction before R07 regression).
2. T08 `-sverilog +define+TEST_NAME=mixed_seq_test`. R08: 693 accepted, 688 completed, 90 ERROR, 598 APB, five reset aborts, old ERROR cover 10. With same stimulus and no aborted unmapped beats, expect new accepted/first/two-cycle/completed covers each 90, ranges 38/52. Displayed stimulus had 80 adjacent unmapped items, prediction before R07 regression. Check the reset events, R02 ledger and all assertion messages.
3. T01, T05, T06, T04, T02, T03 to recheck alternating directions, BUSY, reset and bursts. Then optionally repeat FI_ADDR/FI_WDATA as separate expected-fail cases. No changes to their expected mismatch semantics.

If random seed differs, use the observed R01 ERROR count rather than hard-coding 21 or 90. R07 success needs compile and simulation PASS on all normal tests, no runtime assertion errors, no SVA-SVFDWEC warnings, and event cover reconciliation with actual completions. The unrelated Linux kernel warning is not targeted. Keep an eye on zero-match cases: T13 consecutive directed ERROR and T20 assertion mutation are still planned. Currently the Scoreboard's printed PASS does not incorporate SVA failures; R05 will introduce a unified verdict.

## Static checks and limitations

30 named assertion properties and 29 explicit cover properties; unique labels, balanced delimiters/begin-end, all assertion declarations matched, no sampled-value function in disable iff. Independent Python check of the displayed prior R08 transaction items: 1293 SEQ context checks (address arithmetic, HBURST, direction and 1 KiB page) passed; this is not sampled bus validation. Independent abstract trace checks: single/three consecutive ERROR, held final, reset cancellation accept; missing first, orphan, prolonged first, APB active during ERROR are rejected. The three-consecutive trace gives 3 exact pair matches versus 1 HRESP-edge match. These are sanity models, not SystemVerilog simulation or SVA mutation results. VCS is not available in the editing environment. Observed user-run evidence is recorded below.

R07 does not implement full AMBA compliance, APB wait-state/error inputs, exact burst length/end rules, checker reset epoch/APB identity, watchdog or merged coverage. R09 follows to improve reset/HREADY and other functional bins; R10 adds directed tests; R03–R06 and R11–R12 remain required for final sign-off.

## Observed regression — December 28, 2026

Owner-provided EDA Playground VCS logs/excerpts associated with HDL revision [`e0259e1`](https://github.com/tank343/AHB2APB_Verification/commit/e0259e193a3dfc33e93966e753abbe19afc20d2d). The eight runs are identified by actual test scenario/class, not the older embedded TEST banner numbers in some classes. All eight report PASS, zero R02 mismatches and no runtime assertion failure or SVA-SVFDWEC warning in the supplied logs. Some excerpts start after the compile header, so absence of a warning in them is not independent proof about any omitted lines. Two supplied logs retain the unrelated Linux kernel warning. No local VCS execution, exact uploaded-source hashes, explicit seed records, or UCD database available.

| Test | Class | Accepted | Completed | OKAY/APB | ERROR | Reset abort | BUSY | ERROR pair matches | Result |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| T01 | back_to_back_transfer_seq_test | 15 | 15 | 15 | 0 | 0 | 0 | 0 | PASS |
| T02 | back_to_back_write_seq_test | 30 | 30 | 30 | 0 | 0 | 0 | 0 | PASS |
| T03 | normal_burst_seq_test | 120 | 120 | 120 | 0 | 0 | 0 | 0 | PASS |
| T04 | burst_seq_w_reset_test | 328 | 325 | 325 | 0 | 3 | 0 | 0 | PASS |
| T05 | burst_seq_w_busy_in_read_trans | 198 | 198 | 198 | 0 | 0 | 358 | 0 | PASS |
| T06 | burst_seq_w_busy_in_read_write_trans | 120 | 120 | 120 | 0 | 0 | 196 | 0 | PASS |
| T07 | error_injection_seq_test | 70 | 70 | 49 | 21 | 0 | 0 | 21 | PASS |
| T08 | mixed_seq_test | 693 | 688 | 598 | 90 | 5 | 141 | 90 | PASS |
| **Total** | | **1574** | **1566** | **1455** | **111** | **8** | **695** | **111** | **8/8 PASS** |

All counts match the previous R08 positive run. Every test reconciles acceptance/completion/abort, generator/driver/observed BUSY, AHB mapped/unmapped response, APB SETUP/ACCESS and R02 ledger. Across the regression, observed owned APB ACCESS = 1455, owned APB WRITE and drained WRITE completion = 549, mapped READ data available = 906, memory readbacks = 30 and zero reference failures. Error covers accepted/first/exact pair/completed each equal 111; low/high unmapped = 51/60. T07 exact pair match 21 (old 4), consecutive 17; T08 exact pair match 90 (old 10), consecutive 80. Thus 111/111 observed ERROR completions have the corresponding exact pair count, versus 14/111 in R08. No unmapped aborts in these runs. This is per-event reconciliation for the observed stimulus, not full protocol proof.

### Observed cover-property matches (sum across eight positive runs)

| Cover property | Match count |
|---|---:|
| `c_1_1_1_htrans_stable_wait` | 3018 |
| `c_1_2_1_haddr_stable_wait` | 3018 |
| `c_1_2_2_haddr_stable_busy` | 695 |
| `c_1_2_3_haddr_word_aligned` | 4402 |
| `c_1_2_4_haddr_burst_calc` | 1988 |
| `c_1_2_5_burst_context` | 1988 |
| `c_1_3_1_hwrite_stable_wait` | 3018 |
| `c_1_3_2_hwrite_stable_busy` | 695 |
| `c_1_3_4_hwrite_same_in_burst` | 1988 |
| `c_1_3_5_hburst_stable_wait` | 3018 |
| `c_1_4_1_hwdata_stable_wait` | 1716 |
| `c_1_4_2_busy_overlaps_stalled_write` | 69 |
| `c_1_6_consecutive_error` | 97 |
| `c_1_6_error_accepted` | 111 |
| `c_1_6_error_completed` | 111 |
| `c_1_6_error_first` | 111 |
| `c_1_6_error_last_stall` | 0 |
| `c_1_6_error_unmapped_high` | 60 |
| `c_1_6_error_unmapped_low` | 51 |
| `c_1_6_two_cycle_error_resp` | 111 |
| `c_2_1_apb_setup_to_access` | 1455 |
| `c_2_2_apb_access_signals_stable` | 1455 |
| `c_2_2a_apb_access_ends` | 1455 |
| `c_2_3_2_paddr_word_aligned` | 2910 |
| `c_2_6_1_pselx_corresponds_paddr` | 2910 |
| `c_3_1_owned_apb_access` | 1455 |
| `c_3_2_owned_apb_write` | 549 |
| `c_3_3_read_data_available` | 906 |
| `c_3_4_write_committed` | 549 |

**28 of 29 cover properties have a nonzero match** in at least one observed run (28/29 = 96.55% event-label hit ratio, not VCS assertion pass percentage, merged functional coverage, or proof that all assertion failure paths are detected). Only `c_1_6_error_last_stall` is unhit. HREADYIN stays high in the current driver, so a held final ERROR cannot be exercised by repeating the same random stimulus; add a deliberate HREADYIN-low scenario/driver support in the directed-test phase (T13 or T12 as appropriate). R07 negative SVA mutation validation remains planned T20; R02 FI_ADDR/FI_WDATA not rerun on R07.

### Functional coverage (unchanged legacy definitions)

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
| **Per-test maximum** | **100.00%** | **100.00%** | **100.00%** | **33.33%** | **95.83%** |

No change from R08, as expected for an assertion-only patch. R09 needs phase-correct reset and ready coverage plus per-bin gap analysis; results are not merged. Retain the R08/R07 baseline for comparison. The R07 positive regression checkpoint is complete; directed and mutation coverage closure and R03–R06/R10–R12 remain pending.
