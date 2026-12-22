# Coverage closure step R01 — transaction diagnostics

Status: **diagnostic baseline regression complete; 8/8 observed PASS in VCS; R02–R05 checker closure and coverage sign-off pending**. This step adds observation and
accounting only. It does not change RTL, transaction randomization constraints,
clocking, assertion checks or coverage bins; it does not yet change the overall
test verdict. See [the detailed verification specification](VerificationSpecification_Detailed.xlsx)
and the Roadmap sheet.

## Counters

| Log prefix | Interpretation |
|---|---|
| `TXN_GEN` | Every item placed in the generator-to-driver mailbox. `valid` counts NONSEQ/SEQ with reset deasserted; `reset_commands`, IDLE, explicit BUSY and unknown/other are separate. `busy_requested` counts inserted BUSY cycles requested by non-reset items, not observed BUSY. |
| `TXN_DRV` | Items dequeued, valid/reset items dequeued, items whose send task returned, and driver-side valid/BUSY handshakes. These reflect the existing driver's wait completion, not an independent bus proof. |
| `TXN_AHB` | Monitor counts accepted addresses (HRESETn=1 and HREADYIN/HREADYOUT=1 and NONSEQ/SEQ), completed data phases (OKAY/ERROR/other), pending accepted addresses removed on reset, still pending addresses, post-initial reset events, completed mailbox entries discarded on reset, BUSY at a ready edge, and maximum outstanding requests. |
| `TXN_APB` | Selected one-hot SETUP cycles and observed selected ACCESS cycles. Fixed-latency APB; no PREADY port. |
| `TXN_CHECK` | Mapped AHB/APB pairs consumed by the scoreboard, unmapped AHB responses checked, and remaining mailbox sizes. A consumed pair is not necessarily a passing check; see SCB summary. |

For completed non-reset tests, compare:

```text
GEN.items = GEN.valid + GEN.reset_commands + GEN.idle + GEN.explicit_busy + GEN.other
GEN.items = DRV.dequeued = DRV.returned
GEN.valid = DRV.valid_dequeued = DRV.valid_handshakes = AHB.accepted
AHB.accepted = AHB.completed + AHB.reset_abort + AHB.pending
AHB.completed = AHB.okay + AHB.error + AHB.other_resp
AHB.completed = CHECK.mapped_checked + CHECK.unmapped_checked
APB.setup_cycles = APB.access = CHECK.mapped_checked
CHECK.mapped_checked = AHB.okay (for a passing test)
CHECK.unmapped_checked = AHB.error (for a passing test)
```

For a clean non-reset run, pending/discarded_completed/other_resp/mailboxes
must be zero. Reset commands are not valid transfers; accepted pending
transfers aborted by reset are not successful completions. APB SETUP or
ACCESS may have occurred before an AHB reset abort; do **not** simply assume
every difference is a reset abort. R04 will implement a reset epoch/commit
ledger. R02–R03 will add independent expected-item and one-to-one APB checking,
and R05 will integrate all errors into the final verdict.

## EDA Playground regression

Replace exactly these six existing tabs with the versions from this commit:

- `ahb_generator.sv`
- `ahb_driver.sv`
- `ahb_monitor.sv`
- `apb_monitor.sv`
- `scoreboard.sv`
- `environment.sv`

No change to design.sv, RTL, interfaces, assertions or test classes.
Use Synopsys VCS with SystemVerilog enabled; keep assertions enabled.
The first run uses `+define+TEST_NAME=back_to_back_transfer_seq_test`.

T01 acceptance targets: 16 generated items
(15 valid + 1 final IDLE), 15 driver and monitor accepted transfers,
15 AHB completions, 15 APB SETUP and ACCESS, 15 mapped checks,
0 error/abort/pending/BUSY/discarded, and no scoreboard or SVA errors.
T02 acceptance targets: 32 items (30 valid + 2 IDLE), 30 mapped completions and 15 successful memory readbacks.
Run T03/T05/T06/T07, then reset-containing T04/T08 to audit aborts,
BUSY, expected errors and discrepancies. Preserve all TXN lines,
the scoreboard and memory summaries, assertion messages and coverage.

No commercial SystemVerilog simulator is available in the editing environment.
Static checks compared randomization calls and interface-driving statements
with the original, checked event control counts, diagnostic argument arity
and member references. T01–T04 and T06 compilation and simulation, and T05/T07/T08 simulation results were observed in the owner's VCS logs.
All eight baseline results have been reviewed for R01 aggregate accounting.
Further negative, directed, multi-seed and per-ID verification is still pending.

## Observed R01 regression — 2026-12-22

Source: owner-provided EDA Playground/VCS X-2025.06-SP1 logs after copying
the six R01 files from [implementation commit f049332](https://github.com/tank343/AHB2APB_Verification/commit/f04933293c2ffa04ad5e460471302113eb5f42f4).
The five new TXN summary lines confirm the instrumentation executed. Exact
HDL commit/seed are not printed in the run logs. These are observed results,
not simulations run by the repository editor.

| Counter / result | T01 back_to_back_transfer_seq_test | T02 back_to_back_write_seq_test | T03 normal_burst_seq_test | T04 burst_seq_w_reset_test | T05 burst_seq_w_busy_in_read_trans | T06 burst_seq_w_busy_in_read_write_trans | T07 error_injection_seq_test | T08 mixed_seq_test |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Generated items (valid / idle) | 16 (15 / 1) | 32 (30 / 2) | 168 (148 / 20) | 322 (274 / 39) | 196 (176 / 20) | 168 (148 / 20) | 107 (95 / 12) | 727 (630 / 92) |
| Driver dequeued / returned | 16 / 16 | 32 / 32 | 168 / 168 | 322 / 322 | 196 / 196 | 168 / 168 | 107 / 107 | 727 / 727 |
| Driver valid handshake | 15 | 30 | 148 | 274 | 176 | 148 | 95 | 630 |
| AHB accepted / completed | 15 / 15 | 30 / 30 | 148 / 148 | 274 / 266 | 176 / 176 | 148 / 148 | 95 / 95 | 630 / 625 |
| AHB OKAY / ERROR / other | 15 / 0 / 0 | 30 / 0 / 0 | 148 / 0 / 0 | 266 / 0 / 0 | 176 / 0 / 0 | 148 / 0 / 0 | 61 / 34 / 0 | 563 / 62 / 0 |
| AHB abort / pending / discarded completed | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 8 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 5 / 0 / 0 |
| Reset commands / post-initial reset events | 0 / 0 | 0 / 0 | 0 / 0 | 9 / 9 | 0 / 0 | 0 / 0 | 0 / 0 | 5 / 5 |
| BUSY requested / actual | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 303 / 303 | 289 / 289 | 0 / 0 | 180 / 180 |
| Maximum outstanding | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| APB SETUP / ACCESS | 15 / 15 | 30 / 30 | 148 / 148 | 266 / 266 | 176 / 176 | 148 / 148 | 61 / 61 | 563 / 563 |
| Mapped / unmapped checked | 15 / 0 | 30 / 0 | 148 / 0 | 266 / 0 | 176 / 0 | 148 / 0 | 61 / 34 | 563 / 62 |
| AHB/APB/generator mailbox sizes | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 | 0 / 0 / 0 |
| WRITE / READ | 8 / 7 | 15 / 15 | 60 / 88 | 119 / 147 | 0 / 176 | 60 / 88 | 28 / 33 (mapped; inferred from 61 mapped and 33 reads) | 221 / 342 (mapped; inferred from 563 mapped and 342 reads) |
| Successful memory readbacks | 0 (not targeted) | 15 | 0 (not targeted) | 0 (not targeted) | 0 (not targeted) | 0 (not targeted) | 0 (not targeted) | 15 |
| Scoreboard mismatches / reference failures | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 |
| Simulation time (as reported) | 1430 | 2550 | 11410 | 21570 | 17750 | 16890 | 6910 | 48990 |
| Observed assertion failures | 0 | 0 | 0 | 0 | 0 in excerpt | 0 | 0 in excerpt | 0 in excerpt |
| Verdict and accounting review | PASS | PASS | PASS | PASS (8 aborts counted) | PASS | PASS | PASS (34 expected ERROR) | PASS (5 aborts, 62 expected ERROR) |

### Functional coverage (unchanged vs memory-model baseline)

| Covergroup | T01 | T02 | T03 | T04 | T05 | T06 | T07 | T08 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| SB_AHB_CG | 80.00% | 70.00% | 90.00% | 90.00% | 70.00% | 90.00% | 90.00% | 90.00% |
| SB_APB_CG | 91.67% | 83.33% | 91.67% | 91.67% | 66.67% | 91.67% | 88.89% | 91.67% |
| MON_AHB_CG | 45.45% | 45.45% | 68.18% | 68.18% | 96.97% | 96.97% | 68.18% | 100.00% |
| MON_AHB_RST_CG | 16.67% | 16.67% | 25.00% | 25.00% | 33.33% | 33.33% | 25.00% | 33.33% |
| MON_AHB_HREADY_CG | 66.67% | 66.67% | 83.33% | 83.33% | 95.83% | 95.83% | 83.33% | 95.83% |

All eight tests completed normally with zero reported scoreboard/reference mismatches.
No assertion failure was observed in the supplied logs/excerpts. Six known
SVA-SVFDWEC warnings were present in T01–T04 and T06; compilation warnings cannot be
verified from the T05/T07/T08 summary-only excerpts.
R01 does not change the coverage model, so unchanged coverage and timing are
expected. Per-test coverage is not merged coverage. All eight baseline tests have now been observed and reviewed.

### T03 beat accounting

The T03 owner log shows 20 generated burst sequences: SINGLE ×3 (3 beats),
INCR ×2 (3 + 6 = 9 beats), WRAP4 ×3 (12), INCR4 ×3 (12), WRAP8 ×2 (16),
INCR8 ×2 (16), WRAP16 ×3 (48), INCR16 ×2 (32). Total: 148 valid beats
and 20 IDLE items = 168 generated items. All eight HBURST encodings were
stimulated in this run. Counts reconcile with the AHB and APB monitors and
scoreboard. This is not a proof of every burst's address calculations or
all cross coverage bins; the report records count evidence only.

### T04 reset accounting — key R01 evidence

The observed owner VCS run accounts for the previously unexplained difference
between generated valid transfers and scoreboard completions:
`322 = 274 valid + 39 IDLE + 9 reset commands`;
`274 accepted = 266 completed + 8 reset aborts + 0 pending`.
All 9 reset commands were dequeued, and the AHB monitor observed 9 post-initial
reset events. The aggregate APB SETUP/ACCESS and mapped scoreboard counts were
all 266; zero completed AHB mailbox entries were discarded. No mismatches were
reported. The reset at driver log time 3890 was on INCR8 beat 0
(address 0x8980A290, Hresetn=0), following completion of the previous burst:
consistent with one reset occurring without an outstanding transfer.

A separate offline audit of the user's printed `AHB_TRANS_ITEM` valid items
(Hresetn=1, Htrans=NONSEQ/SEQ), compared as a multiset of address and direction
against `SB_WRITE`/`SB_READ`, found exactly eight generated valid items absent
from the scoreboard and no unexpected address/direction entries. All eight
were the last generated valid beat before a subsequent SEQ reset-command
item (not the reset-command item itself):

| Address | Direction |
|---|---|
| 0x8B24EFAC | WRITE |
| 0x852CC0F4 | READ |
| 0x861DD49C | WRITE |
| 0x8ABC4BB4 | READ |
| 0x84388388 | WRITE |
| 0x8023400C | WRITE |
| 0x853E866C | READ |
| 0x8B3262EC | WRITE |

This is strong observed count and address/direction evidence, not a per-ID
APB commit/abort ledger. The logs do not prove the individual accepted-beat
phase at every reset or that all possible reset timings are covered; aggregate
APB counts alone cannot exclude offsetting loss/duplication. R04 reset epoch
and APB commit synchronization remain planned. Results are owner-provided,
not new runs performed by the repository editor.

### T05 READ burst BUSY accounting

The user's T05 simulation summary (2026-12-22, time 17750) reports
303 generator-requested inserted BUSY cycles, 303 driver BUSY handshakes,
and 303 actual BUSY ready-edge observations. Explicit BUSY items = 0:
these are cycles inserted by the driver from the valid item metadata,
not additional mailbox items. All 176 valid READ beats completed and
matched 176 APB SETUP/ACCESS cycles and scoreboard mapped checks, so BUSY
did not increase the aggregate transfer count. 196 = 176 valid + 20 IDLE.
All mailboxes were empty and no aborts or pending addresses remained.

The supplied cover-property report shows 303 matches for address-stable-BUSY
and HWRITE-stable-BUSY; these are cover property matches, not assertion-pass
counts. HWDATA-stable wait/BUSY have 0 matches in this read-only scenario.
The T05 excerpt contains no compile transcript or detailed transfer log;
the summary is evidence for the aggregate counts, not independent per-beat
matching or all protocol conditions.

### T06 mixed READ/WRITE BUSY accounting

The full owner-provided T06 log reports 289 requested inserted BUSY cycles,
289 driver BUSY handshakes and 289 monitor-observed actual BUSY ready edges.
168 generated items = 148 valid beats + 20 IDLE; 148 accepted, completed,
APB SETUP/ACCESS and mapped scoreboard checks agree. The observed split
is 60 WRITE + 88 READ. No abort, pending, discarded completion, mailbox entry,
scoreboard/reference mismatch, or assertion failure was reported.
HADDR-stable-BUSY and HWRITE-stable-BUSY cover properties match 289 times;
HWDATA-stable-WAIT matches 150 times and HWDATA-stable-BUSY matches 123 times
(versus zero matches for the read-only T05). This is cover-property evidence,
not assertion-pass counts or a proof of all write-BUSY combinations.
Six known SVA-SVFDWEC warnings remain. Simulation time: 16890.

### T07 mapped versus unmapped accounting and SVA gap

Owner-provided T07 summary (time 6910) reports 107 items = 95 valid + 12 IDLE.
All 95 accepted addresses completed: 61 OKAY and 34 ERROR.
APB SETUP = ACCESS = mapped checks = 61; unmapped checks = 34.
Scoreboard total PASS = 95, FAIL = 0; 33 mapped READs and 0 reference
mismatches, implying 28 mapped WRITEs. No pending, abort, discarded completed,
BUSY, nonempty mailbox or unexpected response was reported.
The expected ERROR response is not a test failure. Aggregate counts do not
prove that each unmapped request created no APB activity; R03 will check
per-transaction correspondence independently.

**SVA gap for R07:** T07 has 34 completed ERROR responses but
`c_1_6_two_cycle_error_resp` reports only 4 matches. The current
[`p_1_6_two_cycle_error_resp`](../tb/assertions/ahb2apb_bridge_props.sv)
triggers on `$rose(Bridge_Top.Hresp)`. In the current RTL
[`APB_Controller_.v`](../rtl/APB_Controller_.v), consecutive unmapped
transfers may transition directly ST_ERR_LAST → ST_ERR_FIRST, with HRESP
remaining 01. Thus a new ERROR can occur without a new HRESP rising edge.
The four cover matches cannot establish coverage of all 34 ERROR timing
sequences. Improve the assertion/cover antecedent to identify the first
ERROR cycle using ERROR + HREADYOUT=0 and check the next cycle, with
an appropriate complementary response/phase check and reset gating.
Validate consecutive ERRORs and compare matched ERROR instances to
monitor-completed errors. Do not claim actual DUT timing violation from
this coverage gap alone. Compiler warnings are not visible in the T07
summary-only excerpt.

### T08 mixed regression accounting

The owner's T08 summary (simulation time 48990) reconciles all counts:
727 items = 630 valid + 5 reset commands + 92 IDLE. 630 accepted = 625
completed + 5 reset aborts + 0 pending. 625 completed = 563 OKAY + 62 ERROR.
APB SETUP = ACCESS = mapped checks = 563; unmapped checks = 62.
180 BUSY requests = 180 driver BUSY handshakes = 180 monitor BUSY ready
edges. 15 successful readbacks, 342 mapped READ and 221 inferred mapped
WRITE, no mismatch/reference fail or residual mailbox entries. All 5 reset
commands were observed as post-initial reset events. T08 confirms the
consecutive-ERROR SVA gap: 62 completed ERROR responses but 10 matches of
the existing rising-edge-triggered cover property; the R07 fix remains
planned. The T08 summary does not establish per-ID reset/commit ownership.

### R01 aggregate closure summary

Across the eight observed runs (not merged coverage):

| Diagnostic | Total |
|---|---:|
| Tests PASS | 8/8 |
| Generated/dequeued/returned items | 1736 each |
| Generated valid/driver handshake/AHB accepted | 1516 each |
| IDLE items | 206 |
| Reset commands / observed post-initial reset events | 14 / 14 |
| AHB completed | 1503 |
| AHB OKAY / ERROR | 1407 / 96 |
| AHB reset abort / pending / discarded completed | 13 / 0 / 0 |
| APB SETUP / ACCESS / mapped checked | 1407 each |
| Unmapped checked | 96 |
| Mapped WRITE / READ | 511 / 896 |
| Successful readbacks | 30 |
| BUSY requested / driver handshake / monitor actual | 772 each |
| Scoreboard/reference mismatches | 0 / 0 |
| Max outstanding observed across tests | 1 |

The prior aggregate difference of 13 generated valid transfers versus
completed transfers is now accounted for by monitor-observed reset aborts
(8 in T04, 5 in T08). This closes R01's baseline diagnostic target only.
All observations are from the owner-supplied single-run logs; no seed/HDL
checkout evidence per EDA Playground run, negative tests, independent
per-ID matching, comprehensive reset-phase proof or merged coverage yet.
Maximum per-test covergroups: SB_AHB 90.00%, SB_APB 91.67%, MON_AHB
100.00%, MON_AHB_RST 33.33%, MON_AHB_HREADY 95.83%. These maxima are not
merged coverage. The 100% MON_AHB_CG result for T08 does not imply complete
protocol or project sign-off. Next: R02 immutable expected-item ledger.

### Why the instrumentation matters (project/interview notes)

Before R01, SCOREBOARD PASS only established checks for pairs actually
consumed (subject to any directed count expectations). R01 adds independently
located diagnostic counters spanning generator, driver, AHB bus monitor,
APB monitor and scoreboard. The following are **hypothetical fault examples**,
not injected-fault simulation results:

- Generator enqueues 16 items, driver dequeues only 15: suspect an unconsumed
  or missing item, or premature end of test.
- Driver reports 15 valid handshakes, AHB monitor accepts 14: investigate
  driver/bus/monitor handshake discrepancy.
- AHB accepts 15 but only 14 complete with 1 pending: simulation has an
  outstanding data phase.
- AHB completes 15 mapped transfers but APB observes 16 ACCESS cycles:
  investigate extra APB transfer, capture error, or duplication.
- SETUP count differs from ACCESS count in a non-reset fixed-latency run:
  investigate incomplete or extra phases; use protocol assertions to check
  individual SETUP-to-ACCESS ordering.
- AHB/APB observe 15 mapped transactions but scoreboard checks only 14:
  investigate unmatched entries or insufficient end-of-test drain.

Counters alone cannot prove unique matching, catch equally offsetting loss
and duplication, or prove reset ordering. R01 is diagnostic only; the final
verdict is not yet gated by these counters. R02/R03 will add independent
matching/ledger and R04 will handle reset epoch and commit/abort classification;
R05 will unify verdict. R01 baseline diagnostic objective is complete; R02–R05 and broader coverage
closure remain pending.