class mixed_seq_test extends base_test;
  function new(virtual ahb_if.AHB_MCB_MP ahb_drv_vif,
               virtual ahb_if.AHB_SCB_MP ahb_mon_vif,
               virtual apb_if.APB_MCB_MP apb_drv_vif,
               virtual apb_if.APB_SCB_MP apb_mon_vif);
    super.new(ahb_drv_vif, ahb_mon_vif, apb_drv_vif, apb_mon_vif);
  endfunction

  task body();
    bit hwrite, busy_state_dis;
    $display("[TEST 8] Mixed Sequence Test - Phase 1: Random Read/Write with BUSY states");
    repeat (20) begin
      hwrite = $urandom_range(0,1);
      busy_state_dis = 0; // Bật chèn BUSY cho cả Đọc và Ghi (phủ SVA 1.2.2, 1.3.2, 1.4.2)
      randcase
        1: env.ahb_agt.gen.single_transaction_gen (0, 1, busy_state_dis, hwrite);
        1: env.ahb_agt.gen.incr_burst_gen         (0, 1, busy_state_dis, hwrite);
        1: env.ahb_agt.gen.wrap4_burst_gen        (0, 1, busy_state_dis, hwrite);
        1: env.ahb_agt.gen.incr4_burst_gen        (0, 1, busy_state_dis, hwrite);
        1: env.ahb_agt.gen.wrap8_burst_gen        (0, 1, busy_state_dis, hwrite);
        1: env.ahb_agt.gen.incr8_burst_gen        (0, 1, busy_state_dis, hwrite);
        1: env.ahb_agt.gen.wrap16_burst_gen       (0, 1, busy_state_dis, hwrite);
        1: env.ahb_agt.gen.incr16_burst_gen       (0, 1, busy_state_dis, hwrite);
      endcase
      repeat ($urandom_range(1,10)) @(env.ahb_agt.drv.vif.ahb_drv_cb);
    end
    
    $display("[TEST 8] Phase 2: Normal burst sequence");
    env.ahb_agt.gen.burst_sequence(0, 1, 1, 20, env.ahb_agt.drv.vif);

    repeat ($urandom_range(1,10)) @(env.ahb_agt.drv.vif.ahb_drv_cb);
    $display("[TEST 8] Phase 3: Back-to-back write/read sequence");
    env.ahb_agt.gen.back_to_back_write_sequence(0, 1, 1, 20, 15, env.ahb_agt.drv.vif);

    repeat ($urandom_range(1,10)) @(env.ahb_agt.drv.vif.ahb_drv_cb);
    $display("[TEST 8] Phase 4: Error address injection (phủ SVA 1.6)");
    env.ahb_agt.gen.burst_sequence(1, 1, 1, 10, env.ahb_agt.drv.vif);
    
    repeat ($urandom_range(1,10)) @(env.ahb_agt.drv.vif.ahb_drv_cb);
    $display("[TEST 8] Phase 5: Burst sequence with reset & recovery");
    env.ahb_agt.gen.burst_sequence(0, 0, 1, 20, env.ahb_agt.drv.vif);
    repeat (20) @(env.ahb_agt.drv.vif.ahb_drv_cb);
    env.ahb_agt.gen.burst_sequence(0, 1, 1, 20, env.ahb_agt.drv.vif);
  endtask  
  
endclass