# AHB to APB Bridge Verification

An AMBA AHB to APB bridge (Verilog) with a class-based SystemVerilog verification environment (no UVM).

## Testbench architecture

![Testbench architecture](docs/tb_architecture.svg)

- **AHB agent:** the generator creates transactions, the driver puts them on the bus, and the monitor samples the bus and collects coverage.
- **APB agent:** the driver models the APB slaves (returns read data), and the monitor captures APB transfers.
- **Scoreboard:** compares AHB and APB transactions (address, data, `PSELx`) and collects coverage.
- **Assertions:** AHB, APB and cross-protocol checks, attached to the DUT with `bind`.

## Address map

| Address range | `Pselx` |
|---|---|
| `0x8000_0000` - `0x83FF_FFFF` | `001` |
| `0x8400_0000` - `0x87FF_FFFF` | `010` |
| `0x8800_0000` - `0x8BFF_FFFF` | `100` |
| Any other address | No APB access, `HRESP = ERROR` |

The error response follows the two-cycle AHB protocol (`HREADY = 0`, then `HREADY = 1`, with `HRESP = ERROR` in both). If the APB side is still busy, the bridge inserts wait states first.

## Files

| Group | Files |
|---|---|
| Design | `design.sv`, `Bridge_top_.v`, `AHB_Slave_Interface_.v`, `APB_Controller_.v` |
| Top and interfaces | `testbench.sv`, `ahb_if.sv`, `apb_if.sv` |
| AHB agent | `ahb_agent.sv`, `ahb_generator.sv`, `ahb_driver.sv`, `ahb_monitor.sv`, `ahb_trans_item.sv`, `ahb_agent_files.svh` |
| APB agent | `apb_agent.sv`, `apb_driver.sv`, `apb_monitor.sv`, `apb_trans_item.sv`, `apb_agent_files.svh` |
| Checking | `environment.sv`, `scoreboard.sv`, `ahb2apb_bridge_props.sv` |
| Tests | `base_test.sv`, `test_files.svh`, `*_test.sv`, `burst_seq_w_busy_*.sv` |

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

## How to run

With Synopsys VCS:

```bash
vcs -full64 -sverilog +define+TEST_NAME=error_injection_seq_test design.sv testbench.sv
./simv
```

On EDA Playground: select **SystemVerilog/Verilog** and **Synopsys VCS**, add `+define+TEST_NAME=<test name>` to **Compile Options**, then click **Run**.

Add `+define+ASSERT_OFF` to disable assertions. The waveform is written to `AHB_APB_Bridge_dump.vcd`.

## Checking the results

Do not rely on `TEST PASSED` alone. Also check that:

- `total` in `AHB2APB_BRIDGE_SCB_SUMMARY` is greater than 0.
- The log has no `[SVA ...]` errors (assertion failures do not affect `TEST PASSED`).
- The summary is printed. `[SB] Timeout` means the simulation stopped early.

## Known limitations

- The FSM infers unintended latches on `Paddr_temp`, `Pwrite_temp` and `Pwdata_temp`.
- The scoreboard still reports `TEST PASSED` when no transaction was checked.

## Credits

APB FSM controller: Hrishikesh S Nair (as stated in the `APB_Controller_.v` header, Maven Silicon project).
