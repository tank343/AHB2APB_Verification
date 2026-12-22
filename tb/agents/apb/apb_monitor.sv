class apb_monitor;

  virtual apb_if.APB_SCB_MP vif;
  mailbox #(apb_trans_item) mon2sb;
  
  static int mon_data_count = 0;
  int unsigned setup_count = 0; // selected APB SETUP cycles sampled before ACCESS
  
  function new(virtual apb_if.APB_SCB_MP vif, mailbox #(apb_trans_item) mon2sb);
    this.vif = vif;
    this.mon2sb = mon2sb;
  endfunction 
  
  task run();
    repeat (2) @(vif.apb_mon_cb);
    forever begin 
      collect_data();
    end 
  endtask 
  
  task collect_data();
    apb_trans_item  xtn;
    xtn = new();
    
    // Wait for APB enable (setup + enable phase complete)
    do begin
      @(vif.apb_mon_cb);
      if (vif.apb_mon_cb.Hresetn === 1'b1 &&
          vif.apb_mon_cb.Penable === 1'b0 &&
          (vif.apb_mon_cb.Pselx === 3'b001 ||
           vif.apb_mon_cb.Pselx === 3'b010 ||
           vif.apb_mon_cb.Pselx === 3'b100))
        setup_count++;
    end while (!(vif.apb_mon_cb.Hresetn === 1'b1 &&
             vif.apb_mon_cb.Penable === 1'b1 &&
             (vif.apb_mon_cb.Pselx != 3'b000)));
    
    xtn.Penable = vif.apb_mon_cb.Penable;
    xtn.Paddr = vif.apb_mon_cb.Paddr;
    xtn.Pwrite  = vif.apb_mon_cb.Pwrite;
    xtn.Pselx   = vif.apb_mon_cb.Pselx;
    
    if(xtn.Pwrite == 1) 
      xtn.Pwdata = vif.apb_mon_cb.Pwdata;
    else 
      xtn.Prdata = vif.apb_mon_cb.Prdata;
    
    //xtn.print();
    mon2sb.put(xtn);
    
    mon_data_count++;
  endtask 
endclass
