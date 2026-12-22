# Coverage closure step R01 — transaction diagnostics

Status: **implemented; VCS regression pending**. This step adds observation and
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

Expected T01 counts (not new simulation results): 16 generated items
(15 valid + 1 final IDLE), 15 driver and monitor accepted transfers,
15 AHB completions, 15 APB SETUP and ACCESS, 15 mapped checks,
0 error/abort/pending/BUSY/discarded, and no scoreboard or SVA errors.
The next run T02 should have 30 valid transfers and 15 readbacks.
Run T03/T05/T06/T07, then reset-containing T04/T08 to audit aborts,
BUSY, expected errors and discrepancies. Preserve all TXN lines,
the scoreboard and memory summaries, assertion messages and coverage.

No commercial SystemVerilog simulator is available in the editing environment.
Static checks compared randomization calls and interface-driving statements
with the original, checked event control counts, diagnostic argument arity
and member references. Actual compilation, scheduling and regression remain
to be checked in VCS. Do not mark R01 Done until simulation evidence is reviewed.
