class ahb_monitor;
  virtual ahb_if.AHB_SCB_MP vif;
  mailbox #(ahb_trans_item) mon2sb;
  mailbox #(ahb_observation_t) obs2sb;
  
  static int outstanding_num = 0;
  static int mon_data_count = 0;

  // R01: count sampled address/data handshakes, not generator requests.
  int unsigned accepted_count = 0;
  int unsigned completed_okay = 0;
  int unsigned completed_error = 0;
  int unsigned completed_other = 0;
  int unsigned reset_abort_count = 0;
  int unsigned reset_events = 0; // initial reset excluded
  int unsigned discarded_completed_count = 0;
  int unsigned actual_busy_count = 0;
  int unsigned max_outstanding = 0;
  
  // ---------------------------------------------------------------
  // Coverage Groups
  // ---------------------------------------------------------------
  logic [1:0] cur_htrans = 0;
  logic [1:0] prev_htrans = 0;
  
  covergroup mon_ahb_cg;
    option.per_instance = 1;

    PREV_HTRANS: coverpoint prev_htrans {bins trans[] = {[0:3]};}
    CUR_HTRANS : coverpoint cur_htrans {bins trans[] = {[0:3]};}

    CROSS_HTRANS: cross PREV_HTRANS, CUR_HTRANS {
      illegal_bins bad_transition0 = binsof(PREV_HTRANS.trans[0]) && binsof(CUR_HTRANS.trans[1]);
      illegal_bins bad_transition1 = binsof(PREV_HTRANS.trans[0]) && binsof(CUR_HTRANS.trans[3]);
      illegal_bins bad_transition2 = binsof(PREV_HTRANS.trans[1]) && binsof(CUR_HTRANS.trans[0]);
      illegal_bins bad_transition3 = binsof(PREV_HTRANS.trans[1]) && binsof(CUR_HTRANS.trans[2]);
      illegal_bins bad_transition4 = binsof(PREV_HTRANS.trans[3]) && binsof(CUR_HTRANS.trans[2]);
    }
  endgroup
  
  covergroup mon_ahb_rst_cg;
    option.per_instance = 1;
    
    ACTIVE_RST: coverpoint vif.ahb_mon_cb.Hresetn {bins low = {1'b0};}
    CUR_HTRANS: coverpoint cur_htrans {bins trans[] = {[0:3]};}
    CROSS_RST_HTRANS: cross ACTIVE_RST, CUR_HTRANS;
  endgroup
  
  covergroup mon_ahb_hready_cg;
    option.per_instance = 1;
    
    HREADY: coverpoint vif.ahb_mon_cb.Hreadyout {
      bins low  = {1'b0};
      bins high = {1'b1};
    }
    CUR_HTRANS: coverpoint cur_htrans {bins trans[] = {[0:3]};}
    CROSS_HREADY_HTRANS: cross HREADY, CUR_HTRANS;
  endgroup

  covergroup mon_ahb_err_cg;
    option.per_instance = 1;

    ERR_ADDR: coverpoint vif.ahb_mon_cb.Haddr {
      bins err_addr = {[32'h8C00_0000 : 32'hFFFF_FFFF]};
    }
    HRESP_CP: coverpoint vif.ahb_mon_cb.Hresp {
      bins okay  = {1'b0};
      bins error = {1'b1};
    }
    HREADY_CP: coverpoint vif.ahb_mon_cb.Hreadyout {
      bins low  = {1'b0};
      bins high = {1'b1};
    }
    CROSS_HRESP_HREADY: cross HRESP_CP, HREADY_CP;
  endgroup
 
  function new(virtual ahb_if.AHB_SCB_MP vif, mailbox #(ahb_trans_item) mon2sb,
               mailbox #(ahb_observation_t) obs2sb);
    this.vif          = vif;
    this.mon2sb       = mon2sb;
    this.obs2sb       = obs2sb;
    mon_ahb_cg        = new();
    mon_ahb_rst_cg    = new();
    mon_ahb_hready_cg = new();
    mon_ahb_err_cg    = new();
  endfunction

  task run();
    fork
      signal_for_cover_calculate();
      sample_cover();
      collect_data();
    join_none 
  endtask
 
  // Publish a frozen observation at each lifecycle transition. This mailbox
  // is independent of mon2sb and is never flushed on reset.
  task publish_observation(input ahb_observation_kind_t kind,
                           input ahb_trans_item xtn);
    ahb_observation_t obs;
    obs.kind   = kind;
    obs.obs_id = xtn.observed_id;
    obs.addr   = xtn.Haddr;
    obs.wdata  = xtn.Hwdata;
    obs.write  = xtn.Hwrite;
    obs.trans  = xtn.Htrans;
    obs.burst  = xtn.Hburst;
    obs.resp   = xtn.Hresp;
    obs2sb.put(obs);
  endtask

  task collect_data();
    ahb_trans_item dummy_xtn;
    ahb_trans_item addr_q[$];
    ahb_trans_item data_xtn, new_addr_xtn;

    forever begin
      wait (vif.ahb_mon_cb.Hresetn === 1'b1);
      addr_q.delete();
      outstanding_num = 0;

      fork : monitor_threads
        forever begin
          @(vif.ahb_mon_cb);
          if (vif.ahb_mon_cb.Hresetn === 1'b1 &&
              vif.ahb_mon_cb.Hreadyout && vif.ahb_mon_cb.Hreadyin) begin

            // 1. Hoàn tất Data Phase của transfer ở chu kỳ Address Phase trước đó
            // (Xảy ra bất kể Htrans hiện tại là IDLE, BUSY, NONSEQ hay SEQ)
            if (addr_q.size() > 0) begin
              data_xtn = addr_q.pop_front();
              if (data_xtn.Hwrite == 1'b1)
                data_xtn.Hwdata = vif.ahb_mon_cb.Hwdata;
              else
                data_xtn.Hrdata = vif.ahb_mon_cb.Hrdata;

              data_xtn.Hresp = vif.ahb_mon_cb.Hresp;
              mon_data_count++;
              case (data_xtn.Hresp)
                2'b00: completed_okay++;
                2'b01: completed_error++;
                default: completed_other++;
              endcase
              publish_observation(R02_DATA_COMPLETE, data_xtn);
              mon2sb.put(data_xtn);
            end

            // 2. Bắt Address Phase mới nếu là NONSEQ (2'b10) hoặc SEQ (2'b11)
            // (Bỏ qua IDLE 2'b00 và BUSY 2'b01)
            if (vif.ahb_mon_cb.Htrans == 2'b10 || vif.ahb_mon_cb.Htrans == 2'b11) begin
              new_addr_xtn        = new();
              new_addr_xtn.Htrans = vif.ahb_mon_cb.Htrans;
              new_addr_xtn.Hwrite = vif.ahb_mon_cb.Hwrite;
              new_addr_xtn.Haddr  = vif.ahb_mon_cb.Haddr;
              new_addr_xtn.Hburst = vif.ahb_mon_cb.Hburst;
              accepted_count++;
              new_addr_xtn.observed_id = accepted_count;
              addr_q.push_back(new_addr_xtn);
              publish_observation(R02_ADDR_ACCEPT, new_addr_xtn);
            end else if (vif.ahb_mon_cb.Htrans === 2'b01) begin
              actual_busy_count++;
            end

            outstanding_num = addr_q.size();
            if (outstanding_num > max_outstanding)
              max_outstanding = outstanding_num;
          end
        end

        begin
          wait (vif.ahb_mon_cb.Hresetn === 1'b0);
        end
      join_any
      disable monitor_threads;

      // Accepted addresses still pending at sampled reset are aborts.
      // Completed items removed from the scoreboard mailbox are different.
      reset_events++;
      reset_abort_count += addr_q.size();
      // Preserve the identity of accepted-but-aborted AHB beats for R02.
      foreach (addr_q[i])
        publish_observation(R02_RESET_ABORT, addr_q[i]);
      addr_q.delete();
      outstanding_num = 0;
      while (mon2sb.num() > 0) begin
        if (mon2sb.try_get(dummy_xtn))
          discarded_completed_count++;
      end

      wait (vif.ahb_mon_cb.Hresetn === 1'b1);
    end
  endtask

  task signal_for_cover_calculate();
    forever begin
      @(vif.ahb_mon_cb);
      if (!vif.ahb_mon_cb.Hresetn) begin
        prev_htrans = 2'b0;
        cur_htrans  = 2'b0;
      end
      else if (vif.ahb_mon_cb.Hreadyout && vif.ahb_mon_cb.Hreadyin) begin
        prev_htrans = cur_htrans;
        cur_htrans  = vif.ahb_mon_cb.Htrans;
      end
    end
  endtask

  task sample_cover();
    forever begin
      @(vif.ahb_mon_cb);
      mon_ahb_cg.sample();
      mon_ahb_hready_cg.sample();
      mon_ahb_err_cg.sample();
      if (vif.ahb_mon_cb.Hreadyout && vif.ahb_mon_cb.Hreadyin)
        mon_ahb_rst_cg.sample();
    end
  endtask
endclass