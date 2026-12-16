// Scoreboard
// Converted from UVM: uses mailboxes instead of TLM analysis FIFOs.
// Compares AHB and APB transactions; includes functional coverage.

class scoreboard;

    mailbox #(ahb_trans_item) fifo_ahb;
    mailbox #(apb_trans_item) fifo_apb;

    ahb_trans_item ahb_data;
    apb_trans_item apb_data;

    // Coverage sample handles
    ahb_trans_item ahb_cov_data;
    apb_trans_item apb_cov_data;

    int data_verified_count = 0;
    int mismatch_count      = 0;

    // ---------------------------------------------------------------
    // Coverage Groups
    // ---------------------------------------------------------------
    covergroup sb_ahb_cg;
        option.per_instance = 1;

        TRANS: coverpoint ahb_cov_data.Htrans {bins trans[] = {[2:3]};}

        ADDR:  coverpoint ahb_cov_data.Haddr {
            bins first_slave  = {[32'h8000_0000:32'h83ff_ffff]};
            bins second_slave = {[32'h8400_0000:32'h87ff_ffff]};
            bins third_slave  = {[32'h8800_0000:32'h8bff_ffff]};
        }

        DATA_IN:  coverpoint ahb_cov_data.Hwdata {
            bins low = {[0:32'h0000_ffff]};
            bins mid = {[32'h0001_0000:32'hffff_ffff]};
        }

        DATA_OUT: coverpoint ahb_cov_data.Hrdata {
            bins low = {[0:32'h0000_ffff]};
            bins mid = {[32'h0001_0000:32'hffff_ffff]};
        }

        WRITE: coverpoint ahb_cov_data.Hwrite;
    endgroup

    covergroup sb_apb_cg;
        option.per_instance = 1;

        ADDR: coverpoint apb_cov_data.Paddr {
            bins first_slave  = {[32'h8000_0000:32'h83ff_ffff]};
            bins second_slave = {[32'h8400_0000:32'h87ff_ffff]};
            bins third_slave  = {[32'h8800_0000:32'h8bff_ffff]};
        }

        DATA_IN: coverpoint apb_cov_data.Pwdata {
            bins low = {[0:32'h0000_ffff]};
            bins mid = {[32'h0001_0000:32'hffff_ffff]};
        }

        DATA_OUT: coverpoint apb_cov_data.Prdata {
            bins low = {[0:32'h0000_ffff]};
            bins mid = {[32'h0001_0000:32'hffff_ffff]};
        }

        WRITE: coverpoint apb_cov_data.Pwrite;

        SEL: coverpoint apb_cov_data.Pselx {
            bins first_slave  = {3'b001};
            bins second_slave = {3'b010};
            bins third_slave  = {3'b100};
        }

        WRITEXSEL: cross WRITE, SEL;
    endgroup

    // ---------------------------------------------------------------
    // Constructor
    // ---------------------------------------------------------------
    function new(mailbox #(ahb_trans_item) fifo_ahb, mailbox #(apb_trans_item) fifo_apb);
        this.fifo_ahb = fifo_ahb;
        this.fifo_apb = fifo_apb;
        ahb_cov_data  = new();
        apb_cov_data  = new();
        sb_ahb_cg     = new();
        sb_apb_cg     = new();
    endfunction

    // ---------------------------------------------------------------
    // run — processes AHB and APB mailboxes concurrently
    // ---------------------------------------------------------------
    task run();
        fork
            forever begin
                fork
                    begin
                        fifo_ahb.peek(ahb_data);
                        if ((ahb_data.Haddr >= 32'h8000_0000) && (ahb_data.Haddr <= 32'h8BFF_FFFF)) begin
                            fifo_apb.peek(apb_data);
                        end
                    end
                    begin
                        #1000;
                        $display("[SB] Timeout: AHB or APB transaction not received within 1000 time units");
                        $finish;
                    end
                join_any
                disable fork; // Disable the timeout once we have the transactions

                if ((ahb_data.Haddr >= 32'h8000_0000) && (ahb_data.Haddr <= 32'h8BFF_FFFF)) begin
                    fifo_ahb.get(ahb_data);
                    fifo_apb.get(apb_data);

                    ahb_cov_data = ahb_data;
                    sb_ahb_cg.sample();

                    apb_cov_data = apb_data;
                    sb_apb_cg.sample();

                    check_data(ahb_data, apb_data);
                end else begin
                    // Địa chỉ ngoài vùng quản lý -> không có APB transaction, kiểm tra HRESP == 1'b1
                    fifo_ahb.get(ahb_data);
                    $display("[SB_ERR_RESP] @%0t | Out-of-range Haddr=%0h | Hresp=%0b",
                             $time, ahb_data.Haddr, ahb_data.Hresp);
                    if (ahb_data.Hresp !== 1'b1) begin
                        mismatch_count++;
                        $display("[SB] Error Response MISMATCH HADDR=%0h EXP_HRESP=1'b1 HRESP=%0b @time = %0t",
                                 ahb_data.Haddr, ahb_data.Hresp, $time);
                    end
                    data_verified_count++;
                end
            end
        join_none
    endtask

    // ---------------------------------------------------------------
    // check_data — maps expected Pselx and compares AHB vs APB
    // ---------------------------------------------------------------
    function void check_data(ahb_trans_item ahb_data, apb_trans_item apb_data);
        logic [2:0] exp_Pselx;

        if (ahb_data.Hwrite) begin
            $display("[SB_WRITE] @%0t | Haddr=%0h -> Paddr=%0h | Hwdata=%0h -> Pwdata=%0h | Pselx=%0b",
                     $time, ahb_data.Haddr, apb_data.Paddr, ahb_data.Hwdata, apb_data.Pwdata, apb_data.Pselx);
        end else begin
            $display("[SB_READ]  @%0t | Haddr=%0h -> Paddr=%0h | Prdata=%0h -> Hrdata=%0h | Pselx=%0b",
                     $time, ahb_data.Haddr, apb_data.Paddr, apb_data.Prdata, ahb_data.Hrdata, apb_data.Pselx);
        end

        exp_Pselx = ((ahb_data.Haddr[31:24] >= 8'h80) && (ahb_data.Haddr[31:24] < 8'h84)) ? 3'b001 :
                    (ahb_data.Haddr[31:24] < 8'h88) ? 3'b010 :
                    (ahb_data.Haddr[31:24] < 8'h8C) ? 3'b100 : 3'b000;

        if (ahb_data.Hwrite) begin
            compare_data(ahb_data.Hwdata, apb_data.Pwdata, ahb_data.Haddr, apb_data.Paddr, exp_Pselx, apb_data.Pselx);
        end else begin
            compare_data(ahb_data.Hrdata, apb_data.Prdata, ahb_data.Haddr, apb_data.Paddr, exp_Pselx, apb_data.Pselx);
        end
    endfunction

    // ---------------------------------------------------------------
    // compare_data — prints pass/fail for address, data, and PSELx
    // ---------------------------------------------------------------
    function void compare_data(logic [31:0] Hdata, logic [31:0] Pdata,
                               logic [31:0] Haddr, logic [31:0] Paddr,
                               logic [2:0] exp_Pselx, logic [2:0] Pselx);
        bit has_error = 0;

        if (Haddr !== Paddr) begin
            has_error = 1;
            $display("[SB] Address MISMATCH   HADDR=%0h  PADDR=%0h @time = %0t", Haddr, Paddr, $time);
        end

        if (Hdata !== Pdata) begin
            has_error = 1;
            $display("[SB] Data    MISMATCH   HDATA=%0h  PDATA=%0h @time = %0t", Hdata, Pdata, $time);
        end

        if (exp_Pselx !== Pselx) begin
            has_error = 1;
            $display("[SB] PSELx   MISMATCH   EXP_PSELx=%0b  PSELx=%0b @time = %0t", exp_Pselx, Pselx, $time);
        end

        if (has_error)
            mismatch_count++;

        data_verified_count++;
    endfunction

    // ---------------------------------------------------------------
    // report — prints final summary
    // ---------------------------------------------------------------
    task report();
        $display("AHB2APB_BRIDGE_SCB_SUMMARY: total=%0d, pass=%0d, fail=%0d",
                 data_verified_count, data_verified_count - mismatch_count, mismatch_count);
        if (mismatch_count == 0)
            $display("TEST PASSED");
        else
            $display("TEST FAILED!!!");
    endtask

endclass