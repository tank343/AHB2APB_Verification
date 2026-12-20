// test 2 
class back_to_back_write_seq_test extends base_test;
  function new(virtual ahb_if.AHB_MCB_MP ahb_drv_vif, 
               virtual ahb_if.AHB_SCB_MP ahb_mon_vif,
               virtual apb_if.APB_MCB_MP apb_drv_vif,
               virtual apb_if.APB_SCB_MP apb_mon_vif);
    super.new(ahb_drv_vif, ahb_mon_vif, apb_drv_vif, apb_mon_vif);
  endfunction

  // This directed test disables reset, BUSY and injected errors.
  virtual task configure();
    env.sb.expected_total = 30;
    env.sb.expected_readbacks = 15;
  endtask

  task body();
    $display("[TEST 2] Back-to-back single writes followed by reads test");
    env.ahb_agt.gen.back_to_back_write_sequence(0, 1, 1, 15, 15, env.ahb_agt.drv.vif);
  endtask
endclass
