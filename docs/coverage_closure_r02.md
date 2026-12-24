# R02 — Immutable expected-item ledger

**Status: R02 baseline validation complete (10/10 scenarios).** Owner-provided Synopsys VCS X-2025.06-SP1 EDA Playground logs from December 23–24, 2026: eight normal regression runs PASS, and two separate deliberate driver mutations produce the intended R02 FAIL and final TEST FAILED verdict. HDL implementation: [commit `1b70f61`](https://github.com/tank343/AHB2APB_Verification/commit/1b70f61df4b46ff5e09adac1558413bd0758abbf). Exact EDA source hashes and random seeds were not independently captured; this is observed single-run validation, not merged coverage or complete protocol sign-off.

## Why R02 is needed

R01 counted generated requests, accepted addresses, completions and aborts, but did not correlate their contents. A driver could change HADDR or HWDATA before driving a valid transfer. Both AHB and APB monitors could see the same wrong value and their comparisons could pass. R02 adds a separate generator-to-AHB checker before APB pairing.

## Changed HDL files

| File | Change |
|---|---|
| [ahb_trans_item.sv](../tb/agents/ahb/ahb_trans_item.sv) | Packed expected/event value types; non-random observed ID for monitor items |
| [ahb_generator.sv](../tb/agents/ahb/ahb_generator.sv) | Snapshot each intended NONSEQ/SEQ before sending it to driver |
| [ahb_driver.sv](../tb/agents/ahb/ahb_driver.sv) | Optional negative tests only; normal address/data driving remains equivalent |
| [ahb_monitor.sv](../tb/agents/ahb/ahb_monitor.sv) | Publish address acceptance, data completion, reset abort records with independent IDs |
| [ahb_agent.sv](../tb/agents/ahb/ahb_agent.sv) | Pass expected and observation mailboxes |
| [environment.sv](../tb/env/environment.sv) | Create both unbounded mailboxes; connect and collect R02 verdict |
| [scoreboard.sv](../tb/scoreboard/scoreboard.sv) | FIFO expected matching, associative in-flight ledger, field comparisons, count/drain checks and R02-gated final PASS |

The existing RTL, interface, assertion, APB, memory-model and eight test files are unchanged. No new randomization calls or transaction object creations were added. Exact random sequence equivalence should still be checked using recorded seeds in VCS.

## Dataflow and checks

    Generator -- gen2drv (class item) --> Driver --> AHB bus
        |                                             |
        +-- gen2sb (packed expected) --> R02 <-- obs2sb -- Monitor
                                          |
                                 R02 verdict + old scoreboard verdict

The expected packed struct is copied by value before the driver receives its class item. Sequence IDs increment for valid beats only; IDLE, BUSY and reset commands do not create expectations. Each valid address observed at HRESETn=1, HREADYIN=1, HREADYOUT=1 with NONSEQ/SEQ creates a monitor-assigned sequential ID. The scoreboard pops one expected record without blocking, compares address, HWRITE, HTRANS and HBURST, then stores it under the observed ID. It checks the data phase separately on completion; HWDATA is checked for successful mapped writes, HRESP for every completed beat based on the intended address. Read data remains checked by the independent memory model. HSIZE is fixed by existing constraints; the DUT/interface does not expose HSIZE. An accepted beat aborted by reset removes its in-flight record without requiring data completion; unsatisfied expectations, unmatched events and residual entries fail R02. IDs are independent ordinal numbers, not DUT transaction tags. This design assumes in-order AHB transfers. Equal identical requests cannot be individually distinguished merely by comparing their values and order.

## Validation procedure

Replace all seven HDL files in the same EDA Playground before compiling. Do not add them twice. Use the eight existing test names and keep assertions enabled. A clean run must print an R01 summary, R02 ledger/checks, R02 PASS, old scoreboard summary, memory summary and final TEST PASSED with no assertion errors. All R02 mismatch/error counters and FIFO/in-flight counts must be zero. Expected = accepted = completed + aborted; addr_checked = expected; resp_checked = completed.

Observed R02 positive regression (counts exactly match the previously observed R01 runs; random results may vary):

| Test | Expected / accepted | Completed | Aborted | Successful WRITE checks |
|---|---:|---:|---:|---:|
| T01 back_to_back_transfer_seq_test | 15 | 15 | 0 | 8 |
| T02 back_to_back_write_seq_test | 30 | 30 | 0 | 15 |
| T03 normal_burst_seq_test | 148 | 148 | 0 | 60 |
| T04 burst_seq_w_reset_test | 274 | 266 | 8 | 119 |
| T05 burst_seq_w_busy_in_read_trans | 176 | 176 | 0 | 0 |
| T06 burst_seq_w_busy_in_read_write_trans | 148 | 148 | 0 | 60 |
| T07 error_injection_seq_test | 95 | 95 | 0 | 28 |
| T08 mixed_seq_test | 630 | 625 | 5 | 221 |
| **Total (8 runs)** | **1516** | **1503** | **13** | **511** |

All eight tests printed `[R02_RESULT] PASS` and `TEST PASSED`. Every R02 mismatch/error counter, expected FIFO, event FIFO and in-flight ledger size was zero at each final report. Aggregate counts (not a single run): 1,516 address/control comparisons; 1,503 response comparisons; 511 successful mapped WRITE data checks; 896 mapped READ checks (including 30 readbacks); 96 expected ERROR completions; 13 AHB aborts; 1,407 APB ACCESS/SETUP pairs; 772 BUSY handshakes. No scoreboard/reference mismatch, residual legacy mailbox entry or runtime assertion failure was observed. The known six implicit-clock `$past` warnings remain in the seven T01–T07 logs and T08 log.

### Checker sensitivity tests (after clean T01)

Separate simulations, both use T01 and keep assertions enabled:

- Compile with `-sverilog +define+TEST_NAME=back_to_back_transfer_seq_test +define+R02_FAULT_ADDR` to flip address bit 2 on the first valid WRITE driven (word alignment and region unchanged). Expect `[R02_MUTATION] ADDR`, `[R02_ADDR_MISMATCH]`, R02 FAIL and final TEST FAILED.
- Compile with `-sverilog +define+TEST_NAME=back_to_back_transfer_seq_test +define+R02_FAULT_WDATA` to flip data bit 0 on the first valid WRITE's data phase. Expect `[R02_MUTATION] WDATA`, `[R02_WDATA_MISMATCH]`, R02 FAIL and final TEST FAILED.

These flags are opt-in checker tests, **not** errors in ordinary DUT operation. Remove both flags for positive regression. Do not run them on other tests to infer normal protocol compliance. Both negative runs actually reported zero legacy scoreboard mismatches, which demonstrates the new checker's value. These scenarios reuse T01 (no additional test classes).

### Observed checker sensitivity results

| Observed check | T01 baseline | T09 address mutation | T10 data mutation |
|---|---:|---:|---:|
| Expected/accepted/completed | 15 / 15 / 15 | 15 / 15 / 15 | 15 / 15 / 15 |
| Address/control checks | 15 | 15 | 15 |
| WRITE checks | 8 | 8 | 8 |
| Response checks | 15 | 15 | 15 |
| Address mismatches | 0 | 1 | 0 |
| WRITE mismatches | 0 | 0 | 1 |
| Response mismatches | 0 | 0 | 0 |
| Legacy scoreboard pass/fail | 15 / 0 | 15 / 0 | 15 / 0 |
| R02 | PASS | FAIL (expected) | FAIL (expected) |
| Final verdict | TEST PASSED | TEST FAILED!!! | TEST FAILED!!! |
| Scenario outcome | PASS | PASS (caught injected fault) | PASS (caught injected fault) |

**T09**, owner log December 24, 2026 (simulation time units, no timescale assumed):

```text
[R02_MUTATION] ADDR original=88bafb24 driven=88bafb20 @90
[R02_ADDR_MISMATCH] exp_id=1 obs_id=1 addr exp=88bafb24 act=88bafb20 HWRITE exp=1 act=1 HTRANS exp=10 act=10 HBURST exp=000 act=000 @110
[SB_WRITE] @190 | Haddr=88bafb20 -> Paddr=88bafb20 | Hwdata=1546 -> Pwdata=1546 | Pselx=100
```

**T10**, owner log December 24, 2026:

```text
[R02_MUTATION] WDATA original=00001546 driven=00001547 @110
[R02_WDATA_MISMATCH] exp_id=1 addr=88bafb24 exp=00001546 act=00001547 @190
[SB_WRITE] @190 | Haddr=88bafb24 -> Paddr=88bafb24 | Hwdata=1547 -> Pwdata=1547 | Pselx=100
```

Both runs finish normally at simulation time 1430, have exactly one intended mismatch and zero unexpected accepts, orphan terminals, event errors or remaining records. No assertion failure is visible in the supplied runtime excerpts. The recorded covergroup percentages are identical to clean T01: 80.00%, 91.67%, 45.45%, 16.67%, 66.67% respectively (SB_AHB, SB_APB, MON_AHB, MON_AHB_RST, MON_AHB_HREADY). Coverage alone therefore did not distinguish these erroneous stimuli; the independent expected ledger did.

### Reset and error observations

T04 has nine reset events but eight aborted AHB beats (observed IDs 10, 15, 24, 52, 60, 62, 95, 100); one reset occurred with no pending accepted beat. T08 has five reset events and five aborted beats (IDs 373, 380, 397, 456, 463). Reset-abort count and reset-event count need not be equal. T07 and T08 respectively have 34 and 62 expected ERROR completions; there were 4 and 10 matches of the existing rising-edge ERROR cover property, so R07 is still open. R02 does not establish APB commit-versus-AHB-abort ownership or two-cycle ERROR timing completeness.

## Remaining limitations / staged work

- R03: match each expected mapped beat to precisely one APB transfer; prove no APB activity for each unmapped beat (not just aggregate counts).
- R04: reset epoch and APB commit-versus-AHB abort handling; this R02 ledger preserves monitor events but does not fix existing legacy reset mailbox flushing or cross-interface memory ownership.
- R05: unify counters, scoreboard, R02, assertions and timeout/finish paths; currently R02 gates the normal final PASS only. The legacy timeout can still stop without summary.
- R07: consecutive ERROR timing assertion/cover gap as described in R01.
- No new covergroups, test scenarios or RTL features in R02. Coverage percentages need not rise; R02 improves checking strength. The eight positive scenarios and both directed fault injections have been validated on the supplied logs; multi-seed testing, additional checker sensitivity cases, coverage closure and R03 onward remain open.
