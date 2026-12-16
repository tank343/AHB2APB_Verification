// Test 5 — Burst Sequence with BUSY States in Read and Write Transactions
// Drives 20 random AHB read/write burst sequences with BUSY states inserted.

class burst_seq_w_busy_in_read_write_trans extends base_test;
  function new(virtual ahb_if.AHB_MCB_MP ahb_drv_vif,
               virtual ahb_if.AHB_SCB_MP ahb_mon_vif,
               virtual apb_if.APB_MCB_MP apb_drv_vif,
               virtual apb_if.APB_SCB_MP apb_mon_vif);
    super.new(ahb_drv_vif, ahb_mon_vif, apb_drv_vif, apb_mon_vif);
  endfunction

  task body();
    $display("[TEST 5] Burst sequence with BUSY states in both READ and WRITE transactions");
    env.ahb_agt.gen.burst_sequence(0, 1, 0, 20, env.ahb_agt.drv.vif);
  endtask

endclass