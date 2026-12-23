class ahb_driver;
  virtual ahb_if.AHB_MCB_MP vif;
  mailbox #(ahb_trans_item) gen2drv;
  
  static int outstanding_num;
  static int drv_data_count;

  // R01: independent counts of dequeued items and driver handshakes.
  int unsigned dequeued_items = 0;
  int unsigned dequeued_valid = 0;
  int unsigned dequeued_reset = 0;
  int unsigned returned_items = 0;
  int unsigned valid_handshakes = 0;
  int unsigned busy_handshakes = 0;
`ifdef R02_FAULT_ADDR
  bit r02_addr_fault_done = 0;
`endif
`ifdef R02_FAULT_WDATA
  bit r02_wdata_fault_done = 0;
`endif
  bit [31:0] prev_wdata; // Biến lưu dữ liệu ghi để phát trễ 1 nhịp chuẩn AHB
  
  function new (virtual ahb_if.AHB_MCB_MP vif, mailbox #(ahb_trans_item) gen2drv);
    this.vif = vif;
    this.gen2drv = gen2drv; 
  endfunction 
  
  task init();
    @(vif.ahb_drv_cb);
    vif.ahb_drv_cb.Hresetn  <= 1'b0;
    vif.ahb_drv_cb.Htrans   <= 2'b00;
    vif.ahb_drv_cb.Hreadyin <= 1'b1;
    vif.ahb_drv_cb.Haddr    <= 32'd0;
    vif.ahb_drv_cb.Hwrite   <= 1'b0;
    vif.ahb_drv_cb.Hwdata   <= 32'd0;
    vif.ahb_drv_cb.Hburst   <= 3'b000;
    prev_wdata              = 32'd0;
    
    repeat(3) @(vif.ahb_drv_cb);
    vif.ahb_drv_cb.Hresetn  <= 1'b1;
    @(vif.ahb_drv_cb);
  endtask
  
  task run();
    ahb_trans_item xtn;
    forever begin 
      gen2drv.get(xtn);
      dequeued_items++;
      if (xtn.Hresetn === 1'b0)
        dequeued_reset++;
      else if (xtn.Hresetn === 1'b1 &&
               (xtn.Htrans === 2'b10 || xtn.Htrans === 2'b11))
        dequeued_valid++;
      send_to_dut(xtn);
      returned_items++;
    end 
  endtask 
  
  task send_to_dut(ahb_trans_item xtn);
    logic [31:0] addr_to_drive;
    if (xtn.Hresetn == 1'b0) begin 
      $display("[AHB_DRV] Asserting Reset transaction! Hresetn = 0 at %0t", $time);
      vif.ahb_drv_cb.Hresetn  <= 1'b0;
      vif.ahb_drv_cb.Htrans   <= 2'b00;
      vif.ahb_drv_cb.Hreadyin <= 1'b1;
      prev_wdata              = 32'd0;
      repeat(2) @(vif.ahb_drv_cb);
      
      vif.ahb_drv_cb.Hresetn  <= 1'b1;
      @(vif.ahb_drv_cb);
    end 
    else begin 
      repeat(xtn.busy_cycles) begin 
        vif.ahb_drv_cb.Hwrite   <= xtn.Hwrite;
        vif.ahb_drv_cb.Htrans   <= 2'b01; // BUSY
        vif.ahb_drv_cb.Haddr    <= xtn.Haddr;
        vif.ahb_drv_cb.Hburst   <= xtn.Hburst;
        vif.ahb_drv_cb.Hreadyin <= 1'b1;
        vif.ahb_drv_cb.Hwdata   <= prev_wdata; // Giữ data của nhịp trước
        vif.ahb_drv_cb.Hresetn  <= 1'b1;
        
        do @(vif.ahb_drv_cb);
        while (!vif.ahb_drv_cb.Hreadyout);
        busy_handshakes++;
      end
      
      // Optional negative test: corrupt the first valid WRITE address only.
      // The generator snapshot and original object are not altered.
      addr_to_drive = xtn.Haddr;
`ifdef R02_FAULT_ADDR
      if (!r02_addr_fault_done && xtn.Hwrite === 1'b1 &&
          (xtn.Htrans === 2'b10 || xtn.Htrans === 2'b11)) begin
        addr_to_drive = xtn.Haddr ^ 32'h0000_0004;
        r02_addr_fault_done = 1;
        $display("[R02_MUTATION] ADDR original=%08h driven=%08h @%0t",
                 xtn.Haddr, addr_to_drive, $time);
      end
`endif
      // Nhịp hiện tại: Lái địa chỉ MỚI, nhưng lái dữ liệu CŨ (prev_wdata)
      vif.ahb_drv_cb.Hwrite   <= xtn.Hwrite;
      vif.ahb_drv_cb.Htrans   <= xtn.Htrans;
      vif.ahb_drv_cb.Haddr    <= addr_to_drive;
      vif.ahb_drv_cb.Hburst   <= xtn.Hburst;
      vif.ahb_drv_cb.Hreadyin <= 1'b1;
      vif.ahb_drv_cb.Hwdata   <= prev_wdata;
      vif.ahb_drv_cb.Hresetn  <= 1'b1;
      
      do @(vif.ahb_drv_cb);
      while (!vif.ahb_drv_cb.Hreadyout);
      
      if (xtn.Htrans === 2'b10 || xtn.Htrans === 2'b11)
        valid_handshakes++;
      else if (xtn.Htrans === 2'b01)
        busy_handshakes++;

      // Cất dữ liệu của nhịp này lại để nhịp sau mới đẩy ra Hwdata
      prev_wdata = xtn.Hwdata;
`ifdef R02_FAULT_WDATA
      // Mutate the first valid WRITE's following data phase (not its address).
      if (!r02_wdata_fault_done && xtn.Hwrite === 1'b1 &&
          (xtn.Htrans === 2'b10 || xtn.Htrans === 2'b11)) begin
        prev_wdata = xtn.Hwdata ^ 32'h0000_0001;
        r02_wdata_fault_done = 1;
        $display("[R02_MUTATION] WDATA original=%08h driven=%08h @%0t",
                 xtn.Hwdata, prev_wdata, $time);
      end
`endif
      
      if(outstanding_num == 0) begin 
        if(xtn.Htrans == 2'b10 || xtn.Htrans == 2'b11) 
          outstanding_num++;
      end else begin 
        if(xtn.Htrans == 2'b00)
          outstanding_num--;
      end

      if (outstanding_num != 0)
        drv_data_count++;
    end
  endtask  
endclass