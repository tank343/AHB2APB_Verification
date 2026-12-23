# R02 — Immutable expected-item ledger

**Status: implemented; VCS validation pending.** R01 is the observed eight-test baseline. No new simulation outcome or merged coverage is claimed here.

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

Reference counts from R01, not yet measured on R02 (random results may vary):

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

### Checker sensitivity tests (after clean T01)

Separate simulations, both use T01 and keep assertions enabled:

- Compile with `+define+TEST_NAME=back_to_back_transfer_seq_test +define+R02_FAULT_ADDR` to flip address bit 2 on the first valid WRITE driven (word alignment and region unchanged). Expect `[R02_MUTATION] ADDR`, `[R02_ADDR_MISMATCH]`, R02 FAIL and final TEST FAILED.
- Compile with `+define+TEST_NAME=back_to_back_transfer_seq_test +define+R02_FAULT_WDATA` to flip data bit 0 on the first valid WRITE's data phase. Expect `[R02_MUTATION] WDATA`, `[R02_WDATA_MISMATCH]`, R02 FAIL and final TEST FAILED.

These flags are opt-in checker tests, **not** errors in ordinary DUT operation. Remove both flags for positive regression. Do not run them on other tests to infer normal protocol compliance. It is possible for the legacy monitor-to-monitor scoreboard to report zero mismatches in these negative runs, which illustrates the value of the new checker. Confirm using simulation; these are expected outcomes only.

## Remaining limitations / staged work

- R03: match each expected mapped beat to precisely one APB transfer; prove no APB activity for each unmapped beat (not just aggregate counts).
- R04: reset epoch and APB commit-versus-AHB abort handling; this R02 ledger preserves monitor events but does not fix existing legacy reset mailbox flushing or cross-interface memory ownership.
- R05: unify counters, scoreboard, R02, assertions and timeout/finish paths; currently R02 gates the normal final PASS only. The legacy timeout can still stop without summary.
- R07: consecutive ERROR timing assertion/cover gap as described in R01.
- No new covergroups, test scenarios or RTL features in R02. Coverage percentages need not rise; R02 improves checking strength. Validate the existing eight cases, then both fault injections, followed by multi-seed testing.
