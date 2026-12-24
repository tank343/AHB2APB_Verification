# R07 — Assertion and non-vacuous assertion-coverage audit

**Status: implemented; Synopsys VCS regression pending.** Only `tb/assertions/ahb2apb_bridge_props.sv` changes in HDL. R08 observed baseline: [`fe5e8a9`](https://github.com/tank343/AHB2APB_Verification/commit/fe5e8a9804226aac8f609cf925b2840073a7f8ce), [regression evidence](coverage_closure_r08.md). No functional covergroup, stimulus, RTL, APB memory, ledger, interface, or test class changes. The checker still uses the existing `bind Bridge_Top ...` and TB hierarchy `top.in0.Hburst`; HBURST is not a DUT port. Scope: single-clock, word-aligned, single-outstanding non-posted bridge, APB2 fixed latency.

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

1. T07 `-sverilog +define+TEST_NAME=error_injection_seq_test`. Existing R08 run: 70 accepted/completed, 21 ERROR, 49 APB, 13 low and 8 high invalid, old ERROR cover 4. With the same random stimulus and no error aborts, new accepted/first/two-cycle/completed covers should each be 21 and low/high 13/8. Expect nonzero consecutive cover (17 adjacent unmapped items in displayed stimulus; not an observed VCS cover count).
2. T08 `-sverilog +define+TEST_NAME=mixed_seq_test`. R08: 693 accepted, 688 completed, 90 ERROR, 598 APB, five reset aborts, old ERROR cover 10. With same stimulus and no aborted unmapped beats, expect new accepted/first/two-cycle/completed covers each 90, ranges 38/52. Displayed stimulus had 80 adjacent unmapped items, to be confirmed through actual bus cover. Check the reset events, R02 ledger and all assertion messages.
3. T01, T05, T06, T04, T02, T03 to recheck alternating directions, BUSY, reset and bursts. Then optionally repeat FI_ADDR/FI_WDATA as separate expected-fail cases. No changes to their expected mismatch semantics.

If random seed differs, use the observed R01 ERROR count rather than hard-coding 21 or 90. R07 success needs compile and simulation PASS on all normal tests, no runtime assertion errors, no SVA-SVFDWEC warnings, and event cover reconciliation with actual completions. The unrelated Linux kernel warning is not targeted. Keep an eye on zero-match cases: T13 consecutive directed ERROR and T20 assertion mutation are still planned. Currently the Scoreboard's printed PASS does not incorporate SVA failures; R05 will introduce a unified verdict.

## Static checks and limitations

30 named assertion properties and 29 explicit cover properties; unique labels, balanced delimiters/begin-end, all assertion declarations matched, no sampled-value function in disable iff. Independent Python check of the displayed prior R08 transaction items: 1293 SEQ context checks (address arithmetic, HBURST, direction and 1 KiB page) passed; this is not sampled bus validation. Independent abstract trace checks: single/three consecutive ERROR, held final, reset cancellation accept; missing first, orphan, prolonged first, APB active during ERROR are rejected. The three-consecutive trace gives 3 exact pair matches versus 1 HRESP-edge match. These are sanity models, not SystemVerilog simulation or SVA mutation results. VCS is not available in the editing environment. No new measured assertion or functional coverage is claimed before user-run logs.

R07 does not implement full AMBA compliance, APB wait-state/error inputs, exact burst length/end rules, checker reset epoch/APB identity, watchdog or merged coverage. R09 follows to improve reset/HREADY and other functional bins; R10 adds directed tests; R03–R06 and R11–R12 remain required for final sign-off.
