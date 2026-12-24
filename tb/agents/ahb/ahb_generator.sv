// ============================================================================
// File Name: ahb_generator.sv
// Description: AHB Generator block producing single and burst transactions 
//              (INCR, WRAP4, INCR4, WRAP8, INCR8, WRAP16, INCR16) for AHB bus.
// ============================================================================

class ahb_generator;

  mailbox #(ahb_trans_item) gen2drv;
  mailbox #(ahb_expected_beat_t) gen2sb;
  int unsigned expected_published = 0;

  // R01: generator-side accounting (one count per enqueued item).
  int unsigned generated_items = 0;
  int unsigned generated_valid = 0;
  int unsigned generated_reset = 0;
  int unsigned generated_idle = 0;
  int unsigned generated_explicit_busy = 0;
  int unsigned generated_other = 0;
  int unsigned requested_busy_cycles = 0;

  // R08 stimulus diagnostics (intent, NOT observed functional coverage).
  int unsigned r08_wdata_low = 0;
  int unsigned r08_wdata_high = 0;
  int unsigned r08_reads = 0;
  int unsigned r08_slave0 = 0;
  int unsigned r08_slave1 = 0;
  int unsigned r08_slave2 = 0;
  int unsigned r08_unmapped_low = 0;
  int unsigned r08_unmapped_high = 0;
  int unsigned r08_busy_eligible = 0;
  int unsigned r08_busy_selected = 0;
  int unsigned r08_busy_len [0:10] = '{default:0};
  int unsigned r08_burst_starts [0:7] = '{default:0};

  // Constructor
  function new(mailbox #(ahb_trans_item) gen2drv,
               mailbox #(ahb_expected_beat_t) gen2sb);
    this.gen2drv = gen2drv;
    this.gen2sb  = gen2sb;
  endfunction 

  // Sample only valid intended beats, before publishing the R02 snapshot.
  function void count_stimulus(ahb_trans_item item);
    if (item.Hwrite === 1'b1) begin
      if (item.Hwdata <= 32'h0000_FFFF)
        r08_wdata_low++;
      else if (item.Hwdata >= 32'h0001_0000)
        r08_wdata_high++;
    end else if (item.Hwrite === 1'b0)
      r08_reads++;

    if (item.Haddr < 32'h8000_0000)
      r08_unmapped_low++;
    else if (item.Haddr < 32'h8400_0000)
      r08_slave0++;
    else if (item.Haddr < 32'h8800_0000)
      r08_slave1++;
    else if (item.Haddr < 32'h8C00_0000)
      r08_slave2++;
    else if (item.Haddr >= 32'h8C00_0000)
      r08_unmapped_high++;

    if (item.Htrans === 2'b10)
      r08_burst_starts[item.Hburst]++;

    if (item.busy_cycles_dis == 0 && item.Htrans === 2'b11 &&
        item.Hburst != 3'b000) begin
      r08_busy_eligible++;
      if (item.busy_cycles > 0)
        r08_busy_selected++;
      if (item.busy_cycles inside {[0:10]})
        r08_busy_len[item.busy_cycles]++;
    end
  endfunction

  function void report_stimulus();
    $display("[R08_DATA] write_low=%0d write_high=%0d reads=%0d",
             r08_wdata_low, r08_wdata_high, r08_reads);
    $display("[R08_ADDR] slave0=%0d slave1=%0d slave2=%0d unmapped_low=%0d unmapped_high=%0d",
             r08_slave0, r08_slave1, r08_slave2,
             r08_unmapped_low, r08_unmapped_high);
    $display("[R08_BURST] starts SINGLE=%0d INCR=%0d WRAP4=%0d INCR4=%0d WRAP8=%0d INCR8=%0d WRAP16=%0d INCR16=%0d",
             r08_burst_starts[0], r08_burst_starts[1], r08_burst_starts[2],
             r08_burst_starts[3], r08_burst_starts[4], r08_burst_starts[5],
             r08_burst_starts[6], r08_burst_starts[7]);
    $display("[R08_BUSY] eligible=%0d selected=%0d cycles_requested=%0d",
             r08_busy_eligible, r08_busy_selected, requested_busy_cycles);
    $display("[R08_BUSY_LEN] n0=%0d n1=%0d n2=%0d n3=%0d n4=%0d n5=%0d n6=%0d n7=%0d n8=%0d n9=%0d n10=%0d",
             r08_busy_len[0], r08_busy_len[1], r08_busy_len[2],
             r08_busy_len[3], r08_busy_len[4], r08_busy_len[5],
             r08_busy_len[6], r08_busy_len[7], r08_busy_len[8],
             r08_busy_len[9], r08_busy_len[10]);
  endfunction

  // Helper task to push items to mailbox directly
  task send_item (ahb_trans_item tr_item);
    ahb_expected_beat_t expected_beat;

    // Snapshot intent BEFORE the driver can dequeue/mutate the class object.
    // Only actual transfer requests participate; IDLE, BUSY and reset commands
    // do not have an address/data lifecycle. This mailbox is unbounded.
    if (tr_item.Hresetn === 1'b1 &&
        (tr_item.Htrans === 2'b10 || tr_item.Htrans === 2'b11)) begin
      count_stimulus(tr_item);
      expected_published++;
      expected_beat.seq_id = expected_published;
      expected_beat.addr   = tr_item.Haddr;
      expected_beat.wdata  = tr_item.Hwdata;
      expected_beat.write  = tr_item.Hwrite;
      expected_beat.trans  = tr_item.Htrans;
      expected_beat.burst  = tr_item.Hburst;
      gen2sb.put(expected_beat);
    end

    gen2drv.put(tr_item);
    generated_items++;
    if (tr_item.Hresetn === 1'b0) begin
      generated_reset++;
    end else if (tr_item.Hresetn === 1'b1) begin
      case (tr_item.Htrans)
        2'b10, 2'b11: generated_valid++;
        2'b00: generated_idle++;
        2'b01: generated_explicit_busy++;
        default: generated_other++;
      endcase
      // Inserted BUSY cycles requested by the item; not bus observations.
      if (tr_item.busy_cycles > 0)
        requested_busy_cycles += tr_item.busy_cycles;
    end else begin
      generated_other++;
    end
  endtask

  // ---------------------------------------------------------------
  // 1. Generating SINGLE transaction (HBURST = 3'b000)
  // ---------------------------------------------------------------
  task single_transaction_gen (
    bit error = 0, 
    bit rst_dis = 1,
    bit busy_state_dis = 1,
    bit hwrite
  );
    ahb_trans_item xtn;
    logic [31:0]   haddr;
    logic [2:0]    hburst = 3'd0; // 3'b000 = SINGLE

    // First beat: NONSEQ
    xtn = new();
    assert(xtn.randomize() with {
      Htrans          == 2'b10; // NONSEQ
      Hburst          == hburst;
      Hwrite          == hwrite;
      reset_dis       == rst_dis;
      busy_cycles_dis == busy_state_dis;
      error_injection == error;  
    }) else $fatal(1, "[AHB_GEN] Randomize failed at SINGLE beat!");

    haddr = xtn.Haddr;
    $display("[AHB_GEN] SINGLE Transaction (NONSEQ):");
    xtn.print();
    send_item(xtn);

    if (xtn.Hresetn == 1'b0) begin
      $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn.Hresetn);
      return;
    end 

    // Send IDLE after single transfer
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; // IDLE
      error_injection == 1'b0;  
      reset_dis       == 1'b1;  
      busy_cycles_dis == 1'b1;
    }) else $fatal(1, "[AHB_GEN] Randomize failed at IDLE beat!");

    $display("[AHB_GEN] SINGLE End (IDLE):");
    xtn.print();
    send_item(xtn);
  endtask

  // ---------------------------------------------------------------
  // 2. Generating INCR burst (HBURST = 3'b001 - Unspecified length)
  // ---------------------------------------------------------------
  task incr_burst_gen ( 
    bit error = 0,  
    bit rst_dis = 1,
    bit busy_state_dis = 1,
    bit hwrite
  );
    ahb_trans_item xtn;
    ahb_trans_item xtn_next;
    logic [31:0]   haddr;
    logic [7:0]    planned_length;
    logic [2:0]    hburst = 3'd1; // 3'b001 = INCR

    // First beat: NONSEQ
    xtn = new();
    assert(xtn.randomize() with {
      Htrans          == 2'b10; // NONSEQ
      Hburst          == hburst;
      Hwrite          == hwrite;
      reset_dis       == rst_dis;
      busy_cycles_dis == busy_state_dis;
      error_injection == error;
    }) else $fatal(1, "[AHB_GEN] Randomize failed at INCR first beat!");

    haddr = xtn.Haddr;
    planned_length = xtn.length;
    $display("[AHB_GEN] INCR Beat 0 (NONSEQ):");
    xtn.print();
    send_item(xtn);
    $display("[GEN] length = %0d", xtn.length);

    if (xtn.Hresetn == 1'b0) begin
      $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn.Hresetn);
      return;
    end

    // Subsequent beats: SEQ
    for (int i = 0; i < planned_length - 1; i++) begin 
      xtn_next = new();
      assert(xtn_next.randomize() with {
        Htrans          == 2'b11; // SEQ
        Hburst          == hburst;
        Hwrite          == hwrite;
        Haddr           == haddr + 32'd4;
        length          == planned_length;
        error_injection == error;
        reset_dis       == rst_dis;
        busy_cycles_dis == busy_state_dis;
      }) else $fatal(1, "[AHB_GEN] Randomize failed at INCR SEQ beat %0d!", i+1);

      $display("[AHB_GEN] INCR Beat %0d (SEQ):", i+1);
      xtn_next.print();
      haddr = xtn_next.Haddr;
      send_item(xtn_next);

      if (xtn_next.Hresetn == 1'b0) begin
        $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn_next.Hresetn);
        break;
      end
    end  

    // Send IDLE after burst
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; // IDLE
      error_injection == 1'b0; 
      reset_dis       == 1'b1; 
      busy_cycles_dis == 1'b1;
    }) else $fatal(1, "[AHB_GEN] Randomize failed at IDLE beat!");

    $display("[AHB_GEN] INCR End (IDLE):");
    xtn.print();
    send_item(xtn);
  endtask

  // ---------------------------------------------------------------
  // 3. Generating WRAP4 burst (HBURST = 3'b010 - 16-byte boundary)
  // ---------------------------------------------------------------
  task wrap4_burst_gen (
    bit error = 0, 
    bit rst_dis = 1, 
    bit busy_state_dis = 1, 
    bit hwrite
  );
    ahb_trans_item xtn;
    ahb_trans_item xtn_next; 
    logic [31:0]   haddr;
    logic [2:0]    hburst = 3'd2; // 3'b010 = WRAP4

    // First beat: NONSEQ
    xtn = new();
    assert(xtn.randomize() with {
      Htrans          == 2'b10;
      Hburst          == hburst;
      Hwrite          == hwrite;
      reset_dis       == rst_dis;
      busy_cycles_dis == busy_state_dis;
      error_injection == error;
    }) else $fatal(1, "[AHB_GEN] Randomize failed at WRAP4 first beat!");

    haddr = xtn.Haddr;
    $display("[AHB_GEN] WRAP4 Beat 0 (NONSEQ):");
    xtn.print();
    send_item(xtn);

    if (xtn.Hresetn == 1'b0) begin
      $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn.Hresetn);
      return;
    end

    // 3 SEQ Beats with bit-slicing wrap formula (2 bits [3:2])
    for (int i = 0; i < 3; i++) begin
      xtn_next = new();
      assert(xtn_next.randomize() with { 
        Htrans          == 2'b11; // SEQ
        Hburst          == hburst;
        Hwrite          == hwrite; 
        Haddr           == {haddr[31:4], haddr[3:2] + 1'b1, haddr[1:0]};
        error_injection == error; 
        reset_dis       == rst_dis; 
        busy_cycles_dis == busy_state_dis;
      }) else $fatal(1, "[AHB_GEN] Randomize failed at WRAP4 SEQ beat %0d!", i+1);

      $display("[AHB_GEN] WRAP4 Beat %0d (SEQ):", i+1);
      xtn_next.print();
      haddr = xtn_next.Haddr;
      send_item(xtn_next);

      if (xtn_next.Hresetn == 1'b0) begin
        $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn_next.Hresetn);
        break;
      end
    end  

    // Send IDLE after burst
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; 
      error_injection == 1'b0; 
      reset_dis       == 1'b1; 
      busy_cycles_dis == 1'b1;
    });
    $display("[AHB_GEN] WRAP4 End (IDLE):");
    xtn.print();
    send_item(xtn);
  endtask

  // ---------------------------------------------------------------
  // 4. Generating INCR4 burst (HBURST = 3'b011 - 4 beats)
  // ---------------------------------------------------------------
  task incr4_burst_gen (
    bit error = 0, 
    bit rst_dis = 1, 
    bit busy_state_dis = 1, 
    bit hwrite
  );
    ahb_trans_item xtn;
    ahb_trans_item xtn_next;
    logic [31:0]   haddr;
    logic [2:0]    hburst = 3'd3; // 3'b011 = INCR4

    // First beat: NONSEQ
    xtn = new();
    assert(xtn.randomize() with {
      Htrans          == 2'b10;
      Hburst          == hburst;
      Hwrite          == hwrite;
      reset_dis       == rst_dis;
      busy_cycles_dis == busy_state_dis;
      error_injection == error;
    }) else $fatal(1, "[AHB_GEN] Randomize failed at INCR4 first beat!");

    haddr = xtn.Haddr;
    $display("[AHB_GEN] INCR4 Beat 0 (NONSEQ):");
    xtn.print();
    send_item(xtn);

    if (xtn.Hresetn == 1'b0) begin
      $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn.Hresetn);
      return;
    end

    // 3 SEQ Beats
    for (int i = 0; i < 3; i++) begin
      xtn_next = new();
      assert(xtn_next.randomize() with { 
        Htrans          == 2'b11; // SEQ
        Hburst          == hburst; 
        Hwrite          == hwrite;
        Haddr           == haddr + 4; 
        error_injection == error;
        reset_dis       == rst_dis; 
        busy_cycles_dis == busy_state_dis;
      }) else $fatal(1, "[AHB_GEN] Randomize failed at INCR4 SEQ beat %0d!", i+1);

      $display("[AHB_GEN] INCR4 Beat %0d (SEQ):", i+1);
      xtn_next.print();
      haddr = xtn_next.Haddr;
      send_item(xtn_next);

      if (xtn_next.Hresetn == 1'b0) begin
        $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn_next.Hresetn);
        break;
      end
    end

    // Send IDLE after burst
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; 
      error_injection == 1'b0; 
      reset_dis       == 1'b1; 
      busy_cycles_dis == 1'b1;
    });
    $display("[AHB_GEN] INCR4 End (IDLE):");
    xtn.print();
    send_item(xtn);
  endtask

  // ---------------------------------------------------------------
  // 5. Generating WRAP8 burst (HBURST = 3'b100 - 32-byte boundary)
  // ---------------------------------------------------------------
  task wrap8_burst_gen (
    bit error = 0, 
    bit rst_dis = 1, 
    bit busy_state_dis = 1, 
    bit hwrite
  );
    ahb_trans_item xtn;
    ahb_trans_item xtn_next;
    logic [31:0]   haddr;
    logic [2:0]    hburst = 3'd4; // 3'b100 = WRAP8

    // First beat: NONSEQ
    xtn = new();
    assert(xtn.randomize() with {
      Htrans          == 2'b10;
      Hburst          == hburst;
      Hwrite          == hwrite;
      reset_dis       == rst_dis;
      busy_cycles_dis == busy_state_dis;
      error_injection == error;
    }) else $fatal(1, "[AHB_GEN] Randomize failed at WRAP8 first beat!");

    haddr = xtn.Haddr;
    $display("[AHB_GEN] WRAP8 Beat 0 (NONSEQ):");
    xtn.print();
    send_item(xtn);

    if (xtn.Hresetn == 1'b0) begin
      $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn.Hresetn);
      return;
    end

    // 7 SEQ Beats with bit-slicing wrap formula (3 bits [4:2])
    for (int i = 0; i < 7; i++) begin
      xtn_next = new();
      assert(xtn_next.randomize() with { 
        Htrans          == 2'b11; // SEQ
        Hburst          == hburst; 
        Hwrite          == hwrite; 
        Haddr           == {haddr[31:5], haddr[4:2] + 1'b1, haddr[1:0]};
        error_injection == error; 
        reset_dis       == rst_dis; 
        busy_cycles_dis == busy_state_dis;
      }) else $fatal(1, "[AHB_GEN] Randomize failed at WRAP8 SEQ beat %0d!", i+1);

      $display("[AHB_GEN] WRAP8 Beat %0d (SEQ):", i+1);
      xtn_next.print();
      haddr = xtn_next.Haddr;
      send_item(xtn_next);

      if (xtn_next.Hresetn == 1'b0) begin
        $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn_next.Hresetn);
        break;
      end
    end
      
    // Send IDLE after burst
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; 
      error_injection == 1'b0; 
      reset_dis       == 1'b1; 
      busy_cycles_dis == 1'b1;
    });
    $display("[AHB_GEN] WRAP8 End (IDLE):");
    xtn.print();
    send_item(xtn);
  endtask

  // ---------------------------------------------------------------
  // 6. Generating INCR8 burst (HBURST = 3'b101 - 8 beats)
  // ---------------------------------------------------------------
  task incr8_burst_gen (
    bit error = 0, 
    bit rst_dis = 1, 
    bit busy_state_dis = 1, 
    bit hwrite
  );
    ahb_trans_item xtn;
    ahb_trans_item xtn_next;
    logic [31:0]   haddr;
    logic [2:0]    hburst = 3'd5; // 3'b101 = INCR8

    // First beat: NONSEQ
    xtn = new();
    assert(xtn.randomize() with {
      Htrans          == 2'b10;
      Hburst          == hburst;
      Hwrite          == hwrite;
      reset_dis       == rst_dis;
      busy_cycles_dis == busy_state_dis;
      error_injection == error;
    }) else $fatal(1, "[AHB_GEN] Randomize failed at INCR8 first beat!");

    haddr = xtn.Haddr;
    $display("[AHB_GEN] INCR8 Beat 0 (NONSEQ):");
    xtn.print();
    send_item(xtn);

    if (xtn.Hresetn == 1'b0) begin
      $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn.Hresetn);
      return;
    end

    // 7 SEQ Beats
    for (int i = 0; i < 7; i++) begin
      xtn_next = new();
      assert(xtn_next.randomize() with {
        Htrans          == 2'b11; // SEQ
        Hburst          == hburst;
        Hwrite          == hwrite; 
        Haddr           == haddr + 4;
        error_injection == error;
        reset_dis       == rst_dis; 
        busy_cycles_dis == busy_state_dis;
      }) else $fatal(1, "[AHB_GEN] Randomize failed at INCR8 SEQ beat %0d!", i+1);

      $display("[AHB_GEN] INCR8 Beat %0d (SEQ):", i+1);
      xtn_next.print();
      haddr = xtn_next.Haddr;
      send_item(xtn_next);

      if (xtn_next.Hresetn == 1'b0) begin
        $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn_next.Hresetn);
        break;
      end
    end
      
    // Send IDLE after burst
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; 
      error_injection == 1'b0; 
      reset_dis       == 1'b1; 
      busy_cycles_dis == 1'b1;
    });
    $display("[AHB_GEN] INCR8 End (IDLE):");
    xtn.print();
    send_item(xtn);
  endtask

  // ---------------------------------------------------------------
  // 7. Generating WRAP16 burst (HBURST = 3'b110 - 64-byte boundary)
  // ---------------------------------------------------------------
  task wrap16_burst_gen (
    bit error = 0, 
    bit rst_dis = 1, 
    bit busy_state_dis = 1, 
    bit hwrite
  );
    ahb_trans_item xtn;
    ahb_trans_item xtn_next;
    logic [31:0]   haddr;
    logic [2:0]    hburst = 3'd6; // 3'b110 = WRAP16

    // First beat: NONSEQ
    xtn = new();
    assert(xtn.randomize() with {
      Htrans          == 2'b10;
      Hburst          == hburst;
      Hwrite          == hwrite;
      reset_dis       == rst_dis;
      busy_cycles_dis == busy_state_dis;
      error_injection == error;
    }) else $fatal(1, "[AHB_GEN] Randomize failed at WRAP16 first beat!");

    haddr = xtn.Haddr;
    $display("[AHB_GEN] WRAP16 Beat 0 (NONSEQ):");
    xtn.print();
    send_item(xtn);

    if (xtn.Hresetn == 1'b0) begin
      $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn.Hresetn);
      return;
    end

    // 15 SEQ Beats with bit-slicing wrap formula (4 bits [5:2])
    for (int i = 0; i < 15; i++) begin
      xtn_next = new();
      assert(xtn_next.randomize() with { 
        Htrans          == 2'b11; // SEQ
        Hburst          == hburst; 
        Hwrite          == hwrite; 
        Haddr           == {haddr[31:6], haddr[5:2] + 1'b1, haddr[1:0]}; 
        error_injection == error; 
        reset_dis       == rst_dis; 
        busy_cycles_dis == busy_state_dis;
      }) else $fatal(1, "[AHB_GEN] Randomize failed at WRAP16 SEQ beat %0d!", i+1);

      $display("[AHB_GEN] WRAP16 Beat %0d (SEQ):", i+1);
      xtn_next.print();
      haddr = xtn_next.Haddr;
      send_item(xtn_next);

      if (xtn_next.Hresetn == 1'b0) begin
        $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn_next.Hresetn);
        break;
      end
    end
    
    // Send IDLE after burst
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; 
      error_injection == 1'b0; 
      reset_dis       == 1'b1; 
      busy_cycles_dis == 1'b1;
    });
    $display("[AHB_GEN] WRAP16 End (IDLE):");
    xtn.print();
    send_item(xtn);
  endtask

  // ---------------------------------------------------------------
  // 8. Generating INCR16 burst (HBURST = 3'b111 - 16 beats)
  // ---------------------------------------------------------------
  task incr16_burst_gen (
    bit error = 0,
    bit rst_dis = 1, 
    bit busy_state_dis = 1,
    bit hwrite
  );
    ahb_trans_item xtn;
    ahb_trans_item xtn_next;
    logic [31:0]   haddr;
    logic [2:0]    hburst = 3'd7; // 3'b111 = INCR16

    // First beat: NONSEQ
    xtn = new();
    assert(xtn.randomize() with {
      Htrans          == 2'b10;
      Hburst          == hburst;
      Hwrite          == hwrite;
      reset_dis       == rst_dis;
      busy_cycles_dis == busy_state_dis;
      error_injection == error;
    }) else $fatal(1, "[AHB_GEN] Randomize failed at INCR16 first beat!");

    haddr = xtn.Haddr;
    $display("[AHB_GEN] INCR16 Beat 0 (NONSEQ):");
    xtn.print();
    send_item(xtn);

    if (xtn.Hresetn == 1'b0) begin
      $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn.Hresetn);
      return;
    end

    // 15 SEQ Beats
    for (int i = 0; i < 15; i++) begin
      xtn_next = new();
      assert(xtn_next.randomize() with { 
        Htrans          == 2'b11; // SEQ
        Hburst          == hburst; 
        Hwrite          == hwrite; 
        Haddr           == haddr + 4; 
        error_injection == error; 
        reset_dis       == rst_dis; 
        busy_cycles_dis == busy_state_dis;
      }) else $fatal(1, "[AHB_GEN] Randomize failed at INCR16 SEQ beat %0d!", i+1);

      $display("[AHB_GEN] INCR16 Beat %0d (SEQ):", i+1);
      xtn_next.print();
      haddr = xtn_next.Haddr;
      send_item(xtn_next);

      if (xtn_next.Hresetn == 1'b0) begin
        $display("[AHB_GEN] Reset transaction generated! Hresetn = %b", xtn_next.Hresetn);
        break;
      end
    end
    
    // Send IDLE after burst
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; 
      error_injection == 1'b0; 
      reset_dis       == 1'b1; 
      busy_cycles_dis == 1'b1;
    });
    $display("[AHB_GEN] INCR16 End (IDLE):");
    xtn.print();
    send_item(xtn);
  endtask  

  // ---------------------------------------------------------------
  // 9. burst_sequence — Top Scenario controller for Random Stress Test
  // ---------------------------------------------------------------
  task burst_sequence(
    bit error = 0, 
    bit rst_dis = 1, 
    bit busy_state_dis = 1, 
    int transaction_num = 10, 
    virtual ahb_if.AHB_MCB_MP ahb_drv_vif
  );
    repeat (transaction_num) begin
      randcase
        1: single_transaction_gen (error, rst_dis, busy_state_dis, $urandom_range(0,1));
        1: incr_burst_gen         (error, rst_dis, busy_state_dis, $urandom_range(0,1));
        1: wrap4_burst_gen        (error, rst_dis, busy_state_dis, $urandom_range(0,1));
        1: incr4_burst_gen        (error, rst_dis, busy_state_dis, $urandom_range(0,1));
        1: wrap8_burst_gen        (error, rst_dis, busy_state_dis, $urandom_range(0,1));
        1: incr8_burst_gen        (error, rst_dis, busy_state_dis, $urandom_range(0,1));
        1: wrap16_burst_gen       (error, rst_dis, busy_state_dis, $urandom_range(0,1));
        1: incr16_burst_gen       (error, rst_dis, busy_state_dis, $urandom_range(0,1));
      endcase

      // Inter-burst random gap delay
      repeat ($urandom_range(1,10)) @(ahb_drv_vif.ahb_drv_cb);
    end 
  endtask

  // ---------------------------------------------------------------
  // 10. Back-to-back SINGLE writes followed by reads (Write-Read Back)
  // ---------------------------------------------------------------
  task back_to_back_write_sequence(
    bit error = 0, 
    bit rst_dis = 1, 
    bit busy_state_dis = 1, 
    int write_transaction_num = 5,
    int read_transaction_num  = 5,
    virtual ahb_if.AHB_MCB_MP ahb_drv_vif
  );
    ahb_trans_item xtn;
    logic [31:0]   addr_queue[$]; // Dynamic queue to track written addresses
    // Keep the existing API, but SINGLE transfers cannot insert BUSY.
    if (busy_state_dis == 1'b0)
      $display("[R08_STIM] BUSY suppressed for back-to-back SINGLE sequence");

    // --- Phase 1: Back-to-Back WRITE transfers ---
    repeat (write_transaction_num) begin

      // Actual WRITE beat
      xtn = new();
      assert(xtn.randomize() with {
        Htrans          == 2'b10;  // NONSEQ
        Hburst          == 3'b000; // SINGLE
        Hwrite          == 1'b1;   // WRITE
        error_injection == error;
        reset_dis       == rst_dis;
        busy_cycles_dis == 1'b1;
      }) else $fatal(1, "[AHB_GEN] Randomize failed (back-to-back write)");

      addr_queue.push_back(xtn.Haddr); // Store write address
      $display("[AHB_GEN] Back-to-Back WRITE -> Addr: 0x%0h", xtn.Haddr);
      xtn.print();
      send_item(xtn);
    end

    // IDLE after WRITE sequence
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; 
      Hresetn         == 1'b1; 
      Hwrite          == 1'b1; 
      error_injection == 1'b0; 
      reset_dis       == 1'b1; 
      busy_cycles_dis == 1'b1; 
    });
    send_item(xtn);

    // Clock-synchronized inter-sequence delay
    repeat ($urandom_range(1, 10)) @(ahb_drv_vif.ahb_drv_cb);

    // --- Phase 2: Back-to-Back READ transfers ---
    // --- Phase 2: Back-to-Back READ transfers ---
    repeat (read_transaction_num) begin
      logic [31:0] target_addr;
      bit          has_target_addr;

      // Lấy địa chỉ ra biến tạm TRƯỚC khi gọi randomize()
      if (addr_queue.size() > 0) begin
        target_addr     = addr_queue.pop_front();
        has_target_addr = 1'b1;
      end else begin
        has_target_addr = 1'b0;
      end

      // Actual READ beat matching written addresses
      xtn = new();
      assert(xtn.randomize() with {
        Htrans          == 2'b10;  // NONSEQ
        Hburst          == 3'b000; // SINGLE
        Hwrite          == 1'b0;   // READ
        
        if (has_target_addr) 
          Haddr == target_addr;

        error_injection == error;
        reset_dis       == rst_dis;
        busy_cycles_dis == 1'b1;
      }) else $fatal(1, "[AHB_GEN] Randomize failed (back-to-back read)");

      $display("[AHB_GEN] Back-to-Back READ <- Addr: 0x%0h", xtn.Haddr);
      xtn.print();
      send_item(xtn);
    end

    // Final IDLE after READ sequence
    xtn = new();
    assert(xtn.randomize() with { 
      Htrans          == 2'b00; 
      Hresetn         == 1'b1; 
      Hwrite          == 1'b0; 
      error_injection == 1'b0; 
      reset_dis       == 1'b1; 
      busy_cycles_dis == 1'b1; 
    });
    send_item(xtn);
  endtask

endclass : ahb_generator