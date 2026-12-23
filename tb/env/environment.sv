
`include "ahb_agent_files.svh"
`include "apb_agent_files.svh"
`include "scoreboard.sv"

class environment;

  virtual ahb_if.AHB_MCB_MP ahb_drv_vif;
  virtual ahb_if.AHB_SCB_MP ahb_mon_vif;
  virtual apb_if.APB_MCB_MP apb_drv_vif;
  virtual apb_if.APB_SCB_MP apb_mon_vif;
  
  ahb_agent   ahb_agt;
  apb_agent   apb_agt;
  scoreboard  sb;
  
  mailbox #(ahb_trans_item) ahb_mon2sb;
  mailbox #(apb_trans_item) apb_mon2sb;
  // R02 channels: unbounded, by-value records, not the old AHB/APB pair FIFO.
  mailbox #(ahb_expected_beat_t) gen2sb;
  mailbox #(ahb_observation_t) obs2sb;
  
  function new(virtual ahb_if.AHB_MCB_MP ahb_drv_vif, virtual ahb_if.AHB_SCB_MP ahb_mon_vif,
			   virtual apb_if.APB_MCB_MP apb_drv_vif, virtual apb_if.APB_SCB_MP apb_mon_vif);
	this.ahb_drv_vif = ahb_drv_vif;
	this.ahb_mon_vif = ahb_mon_vif;
	this.apb_drv_vif = apb_drv_vif;
	this.apb_mon_vif = apb_mon_vif;
	ahb_mon2sb = new();
    apb_mon2sb = new();
    gen2sb = new();
    obs2sb = new();
    
    ahb_agt = new(ahb_drv_vif, ahb_mon_vif, ahb_mon2sb, gen2sb, obs2sb);
        apb_agt = new(apb_drv_vif, apb_mon_vif, apb_mon2sb);
        sb      = new(ahb_mon2sb, apb_mon2sb, ahb_mon_vif, gen2sb, obs2sb);
    endfunction

    task start();
        ahb_agt.start();
        apb_agt.start();
        sb.run();
    endtask

    task report();
        bit r02_ok;
        // R01 diagnostics retained; R02 adds an independent AHB intent verdict.
        // Full APB ownership/reset synchronization and unified verdict remain later steps.
        $display("[TXN_GEN] items=%0d valid=%0d reset_commands=%0d idle=%0d explicit_busy=%0d other=%0d busy_requested=%0d",
                 ahb_agt.gen.generated_items, ahb_agt.gen.generated_valid,
                 ahb_agt.gen.generated_reset, ahb_agt.gen.generated_idle,
                 ahb_agt.gen.generated_explicit_busy, ahb_agt.gen.generated_other,
                 ahb_agt.gen.requested_busy_cycles);
        $display("[TXN_DRV] dequeued=%0d valid_dequeued=%0d reset_dequeued=%0d returned=%0d valid_handshakes=%0d busy_handshakes=%0d",
                 ahb_agt.drv.dequeued_items, ahb_agt.drv.dequeued_valid,
                 ahb_agt.drv.dequeued_reset, ahb_agt.drv.returned_items,
                 ahb_agt.drv.valid_handshakes, ahb_agt.drv.busy_handshakes);
        $display("[TXN_AHB] accepted=%0d completed=%0d okay=%0d error=%0d other_resp=%0d reset_abort=%0d pending=%0d reset_events=%0d discarded_completed=%0d actual_busy=%0d max_outstanding=%0d",
                 ahb_agt.mon.accepted_count, ahb_agt.mon.mon_data_count,
                 ahb_agt.mon.completed_okay, ahb_agt.mon.completed_error,
                 ahb_agt.mon.completed_other, ahb_agt.mon.reset_abort_count,
                 ahb_agt.mon.outstanding_num, ahb_agt.mon.reset_events,
                 ahb_agt.mon.discarded_completed_count, ahb_agt.mon.actual_busy_count,
                 ahb_agt.mon.max_outstanding);
        $display("[TXN_APB] setup_cycles=%0d access=%0d",
                 apb_agt.mon.setup_count, apb_agt.mon.mon_data_count);
        $display("[TXN_CHECK] mapped_checked=%0d unmapped_checked=%0d ahb_mailbox=%0d apb_mailbox=%0d gen_mailbox=%0d",
                 sb.mapped_checked_count, sb.unmapped_checked_count,
                 ahb_mon2sb.num(), apb_mon2sb.num(), ahb_agt.gen2drv.num());
        sb.report_r02(ahb_agt.gen.generated_valid, ahb_agt.gen.expected_published,
                      ahb_agt.mon.accepted_count, ahb_agt.mon.mon_data_count,
                      ahb_agt.mon.reset_abort_count, r02_ok);
        sb.report(r02_ok);
        $display("SB_AHB_CG: %3.2f%% coverage achieved.", sb.sb_ahb_cg.get_inst_coverage());
        $display("SB_APB_CG: %3.2f%% coverage achieved.", sb.sb_apb_cg.get_inst_coverage());
        $display("MON_AHB_CG: %3.2f%% coverage achieved.", ahb_agt.mon.mon_ahb_cg.get_inst_coverage());
        $display("MON_AHB_RST_CG: %3.2f%% coverage achieved.", ahb_agt.mon.mon_ahb_rst_cg.get_inst_coverage());
        $display("MON_AHB_HREADY_CG: %3.2f%% coverage achieved.", ahb_agt.mon.mon_ahb_hready_cg.get_inst_coverage());
    endtask

endclass
