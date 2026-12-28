# AHB to APB Bridge Verification

An AMBA AHB to APB bridge (Verilog) with a class-based SystemVerilog verification environment (no UVM).

## Testbench architecture

![Testbench architecture](docs/tb_architecture.svg)

- **AHB agent:** the generator creates transactions, the driver puts them on the bus, and the monitor samples the bus and collects coverage.
- **APB agent:** the driver models stateful APB memory (commits writes and returns read data), and the monitor captures APB transfers.
- **Scoreboard:** independently compares generator intent to accepted/completed AHB beats (R02), compares AHB and APB transactions (address, data, direction, `PSELx`, `HRESP`), checks reads with independent reference memory, and collects coverage.
- **Assertions:** AHB, APB and cross-protocol checks, attached to the DUT with `bind`.

## Address map

| Address range | `Pselx` |
|---|---|
| `0x8000_0000` - `0x83FF_FFFF` | `001` |
| `0x8400_0000` - `0x87FF_FFFF` | `010` |
| `0x8800_0000` - `0x8BFF_FFFF` | `100` |
| Any other address | No APB access, `HRESP = ERROR` |

The error response uses two cycles (`HREADYOUT = 0`, then `HREADYOUT = 1`, with `HRESP = ERROR` in both). Unmapped requests never select an APB slave.

## Bridge transfer timing

This revision uses a single-outstanding, non-posted bridge: the AHB address and
control are captured only on a valid address-phase handshake. For writes, the
following AHB data phase is captured before APB SETUP. Each mapped transfer
performs one APB SETUP and one ACCESS cycle (fixed-latency APB, no `PREADY`).
The bridge then completes the AHB data phase; for reads, `HRDATA` is registered
at the end of ACCESS and stable before `HREADYOUT` is asserted. A new AHB
address can be accepted on the completion edge. This conservative design trades
throughput for explicit, lossless transaction ownership. The observed eight-test regression passed; see the baseline report below.
Further multi-seed regression and checker improvements are still required.

## Repository structure

```text
AHB2APB_Verification/
├── rtl/                 # Bridge RTL and design.sv entry point
├── tb/
│   ├── interfaces/      # AHB and APB interfaces
│   ├── agents/
│   │   ├── ahb/         # AHB agent, generator, driver, monitor, item
│   │   └── apb/         # APB agent, driver, monitor, item
│   ├── env/             # Verification environment
│   ├── scoreboard/      # Transaction checking and coverage
│   ├── assertions/      # Bound protocol assertions
│   └── top/             # testbench.sv entry point
├── tests/               # Base test, test classes, and test include list
├── sim/                 # VCS filelist and run script
├── docs/                # Testbench architecture diagram
├── .gitignore
└── README.md
```

The RTL has been refactored to use the explicit transfer timing above. The testbench initializes reset before the first clock edge and its assertions use four-state reset guards.
The filelist supplies include search paths so existing include directives
continue to resolve. Compile only the two entry points listed in
`sim/filelist.f`; do not separately compile files that are already included.

## Tests

| `TEST_NAME` | Description |
|---|---|
| `normal_burst_seq_test` | Random bursts |
| `back_to_back_write_seq_test` | Back-to-back writes followed by reads |
| `back_to_back_transfer_seq_test` | Alternating single reads and writes |
| `burst_seq_w_reset_test` | Bursts with reset injection |
| `burst_seq_w_busy_in_read_trans` | Read bursts with `BUSY` cycles |
| `burst_seq_w_busy_in_read_write_trans` | Read and write bursts with `BUSY` cycles (default) |
| `error_injection_seq_test` | Out-of-range address accesses |
| `mixed_seq_test` | Combination of several scenarios |

## Observed regression baseline

**8/8 tests passed** in the owner-provided VCS runs on December 19–20, 2026:
1,503 scoreboard-checked completions (including 96 expected ERROR responses),
zero scoreboard mismatches and no observed assertion failures in the final
runs. See [regression baseline and improvement backlog](docs/regression_baseline.md)
for each test's counts, coverage, source provenance and caveats.

The historical baseline is preserved in [commit `3e0fe40`](https://github.com/tank343/AHB2APB_Verification/commit/3e0fe40f074b48eb2d5438cfa44dbff897066c3d). The current development version is `main`; re-run the eight tests after each change.
The three implicit-clock `$past` guards in the historical observed
simulations produced known warnings. R07 replaces those guards in current
HDL; the eight R07 user-provided logs contain no SVA-SVFDWEC warnings (some are partial compile excerpts). These results are
not merged coverage or proof of complete protocol compliance.

## APB memory model (current main)

The APB driver and scoreboard now maintain **separate sparse associative
arrays** indexed by byte address. The APB driver commits writes at the end
of ACCESS, and returns stored data for reads before the ACCESS completion
edge. The scoreboard updates its independent reference memory from completed
AHB writes with OKAY response; it checks both PRDATA and HRDATA against
the expected value. A later write to the same address replaces the word.

Unwritten words have deterministic address-derived initial contents to
exercise both data ranges: if address bit 2 is set, the word is
`{16'h0000, addr[17:2]}`; otherwise it is `addr ^ 32'hA5A5_5A5A`.
The testbench policy is to clear both memories on observed bridge reset.
There is no change to the bridge RTL or external DUT ports.

In `back_to_back_write_seq_test`, expect 15 checked read-backs
(`[SB_MEM_READBACK]` and `SB_MEMORY_SUMMARY`), not unrelated random values.
The directed test now also requires exactly 30 checked completions and 15
read-backs for a passing scoreboard verdict.
**Memory-model regression: 8/8 tests passed** in the owner-provided VCS runs
on December 21–22, 2026: 1,503 completions (511 mapped writes, 896 mapped
reads, 96 expected ERROR responses), 30 successful readbacks, zero scoreboard
and reference mismatches, and no observed assertion failures. See the
[memory-model regression report](docs/regression_memory_model.md) for per-test
coverage, provenance, and remaining verification work. The HDL at
[`4a060b1`](https://github.com/tank343/AHB2APB_Verification/commit/4a060b161bda86c1dc89bacb8b54186bf83ac439)
is the revision associated with these observed runs.

## Verification specification and coverage closure

Use [VerificationSpecification_Detailed.xlsx](docs/VerificationSpecification_Detailed.xlsx) as the current verification plan: 131 detailed checkpoints, 8 observed baseline tests, 14 proposed test scenarios, a bug/gap register, coverage closure targets, roadmap and future regression run log. `Observed` and `Partial` are not verification sign-off; proposed tests have not yet been implemented or run. Per-test maximum coverage is not merged coverage.

[R01 transaction diagnostics](docs/coverage_closure_r01.md): T01–T08 observed PASS in VCS; baseline diagnostic target complete.

[R02 immutable expected-item ledger](docs/coverage_closure_r02.md): **10/10 observed scenarios met their expected outcome** (8/8 positive regression PASS; 2/2 directed fault injections caught with the intended FAIL verdict). Owner-provided VCS logs, December 23–24, 2026: 1,516 address/control checks, 511 successful WRITE checks, 1,503 response checks, 13 tracked AHB reset aborts, and zero R02 mismatches in all positive runs. Both fault injections had 15/15 legacy scoreboard passes but exactly one independent R02 mismatch. See the linked report for caveats. R03 per-beat APB ownership and R04–R05 remain open.

Previous coverage-first step: [R08 stimulus and constraint improvements](docs/coverage_closure_r08.md). **Observed 10/10 expected results on December 24, 2026**: 8/8 regular PASS and both R02 fault injections detected (expected FAIL). Positive runs: 1,574 accepted AHB beats, 1,566 checked completions, 1,455 APB accesses, 111 expected ERROR responses, eight reset aborts, 695 observed BUSY cycles and zero R02 mismatches. Per-test maximum functional coverage: SB_AHB 100%, SB_APB 100%, MON_AHB 100%, MON_RST 33.33%, MON_HREADY 95.83%; not merged coverage. Directed boundary and multi-seed constraint validation remain open. The R02 HDL baseline remains available at [`051f1da`](https://github.com/tank343/AHB2APB_Verification/commit/051f1da00c60a161245eaccd0d5819dbb88fbada). [R07 assertion and assertion-coverage audit](docs/coverage_closure_r07.md): **8/8 positive VCS regressions observed PASS on December 28, 2026**. The beat-based checker records 111/111 exact ERROR timing matches (old 14/111), including 97 consecutive-error events; 28/29 cover labels have nonzero matches across the supplied logs. Held-final-ERROR coverage and negative SVA mutation tests remain open. No new functional covergroup results or merged coverage. Next: R09 functional bins and R10 directed scenarios, then remaining checker work and merged coverage.

## How to run

### Local Synopsys VCS

From the repository root, with VCS installed and licensed:

```bash
./sim/run.sh error_injection_seq_test
# Optional simulation arguments, such as a reproducible random seed:
./sim/run.sh normal_burst_seq_test +ntb_random_seed=123
```

Equivalently:

```bash
vcs -full64 -sverilog +define+TEST_NAME=error_injection_seq_test -f sim/filelist.f
./simv
```

The filelist paths are relative to the repository root. The run script
automatically changes to that directory. The default test is
`burst_seq_w_busy_in_read_write_trans`.

### EDA Playground

For the existing flat-file playground workflow, use `rtl/design.sv` as
the design entry point and `tb/top/testbench.sv` as the testbench entry
point. Add all files reached by their include directives under their
original basenames. Select SystemVerilog/Verilog and Synopsys VCS, and
add `+define+TEST_NAME=<test name>` to Compile Options.

Add `+define+ASSERT_OFF` to disable assertions when needed for debugging.
The waveform is written to `AHB_APB_Bridge_dump.vcd`.

## Checking the results

Do not rely on `TEST PASSED` alone. Also check that:

- `total` in `AHB2APB_BRIDGE_SCB_SUMMARY` is greater than 0.
- `[R02_RESULT] PASS` is printed and the expected/event queues and ledger are empty.
- The log has no `[SVA ...]` errors (assertion failures do not affect `TEST PASSED`).
- The summary is printed. `[SB] Timeout` means the simulation stopped early.

## Known limitations

- Only fixed-latency 32-bit APB transfers are supported; APB3 wait states and peripheral errors are not modeled.
- The memory checker tracks completed AHB writes. The new R02 ledger covers generator-to-AHB beat matching; per-beat APB ownership (R03), reset epoch/abort synchronization and APB writes completed immediately before AHB abort (R04) still need dedicated checks.
- The scoreboard does not yet include assertion failures in its final verdict.
- See the [baseline backlog](docs/regression_baseline.md#known-limitations-and-improvement-backlog) for the prioritized checker and coverage improvements.

## Credits

APB FSM controller: Hrishikesh S Nair (as stated in the `APB_Controller_.v` header, Maven Silicon project).
