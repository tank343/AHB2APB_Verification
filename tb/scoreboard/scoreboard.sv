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
    int unsigned mapped_checked_count = 0;
    int unsigned unmapped_checked_count = 0;

    // Independent reference: keyed by the AHB address, written only from
    // completed AHB requests (never from APB memory/PWDATA).
    virtual ahb_if.AHB_SCB_MP reset_vif;
    logic [31:0] reference_memory [bit [31:0]];
    int reference_reads = 0;
    int readback_count = 0;
    int reference_mismatch_count = 0;

    // Optional directed-test expectations, disabled for random/reset tests.
    int expected_total = -1;
    int expected_readbacks = -1;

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
    function new(mailbox #(ahb_trans_item) fifo_ahb,
                 mailbox #(apb_trans_item) fifo_apb,
                 virtual ahb_if.AHB_SCB_MP reset_vif);
        this.fifo_ahb = fifo_ahb;
        this.fifo_apb = fifo_apb;
        this.reset_vif = reset_vif;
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
            // Same reset policy as the APB model, but separate storage.
            forever begin
                @(reset_vif.ahb_mon_cb);
                if (reset_vif.ahb_mon_cb.Hresetn !== 1'b1)
                    reference_memory.delete();
            end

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
                    mapped_checked_count++;
                end else begin
                    // Địa chỉ ngoài vùng quản lý -> không có APB transaction, kiểm tra HRESP == 2'b01
                    fifo_ahb.get(ahb_data);
                    $display("[SB_ERR_RESP] @%0t | Out-of-range Haddr=%0h | Hresp=%0b",
                             $time, ahb_data.Haddr, ahb_data.Hresp);
                    if ($isunknown(ahb_data.Haddr) || ahb_data.Hresp !== 2'b01) begin
                        mismatch_count++;
                        $display("[SB] Error Response MISMATCH HADDR=%0h EXP_HRESP=2'b01 HRESP=%0b @time = %0t",
                                 ahb_data.Haddr, ahb_data.Hresp, $time);
                    end
                    data_verified_count++;
                    unmapped_checked_count++;
                end
            end
        join_none
    endtask

    // ---------------------------------------------------------------
    // check_data — maps expected Pselx and compares AHB vs APB
    // ---------------------------------------------------------------
    // Reference reset/default policy is specified independently of the
    // APB driver's storage. The expected value depends only on AHB history.
    function automatic logic [31:0] expected_initial_word(input logic [31:0] addr);
        if (addr[2] == 1'b1)
            return {16'h0000, addr[17:2]};
        return addr ^ 32'hA5A5_5A5A;
    endfunction

    function void check_data(ahb_trans_item ahb_data, apb_trans_item apb_data);
        logic [2:0] exp_Pselx;
        logic [31:0] expected_read;
        bit has_error;
        bit written_before;

        has_error = 0;

        if (ahb_data.Hwrite === 1'b1) begin
            $display("[SB_WRITE] @%0t | Haddr=%0h -> Paddr=%0h | Hwdata=%0h -> Pwdata=%0h | Pselx=%0b",
                     $time, ahb_data.Haddr, apb_data.Paddr, ahb_data.Hwdata, apb_data.Pwdata, apb_data.Pselx);
        end else begin
            $display("[SB_READ]  @%0t | Haddr=%0h -> Paddr=%0h | Prdata=%0h -> Hrdata=%0h | Pselx=%0b",
                     $time, ahb_data.Haddr, apb_data.Paddr, apb_data.Prdata, ahb_data.Hrdata, apb_data.Pselx);
        end

        if (ahb_data.Haddr < 32'h8400_0000)
            exp_Pselx = 3'b001;
        else if (ahb_data.Haddr < 32'h8800_0000)
            exp_Pselx = 3'b010;
        else
            exp_Pselx = 3'b100;

        if ($isunknown({ahb_data.Haddr, apb_data.Paddr}) ||
            ahb_data.Haddr !== apb_data.Paddr) begin
            has_error = 1;
            $display("[SB] Address MISMATCH HADDR=%0h PADDR=%0h @%0t",
                     ahb_data.Haddr, apb_data.Paddr, $time);
        end

        if (exp_Pselx !== apb_data.Pselx) begin
            has_error = 1;
            $display("[SB] PSELx MISMATCH expected=%0b actual=%0b @%0t",
                     exp_Pselx, apb_data.Pselx, $time);
        end

        if ($isunknown({ahb_data.Hwrite, apb_data.Pwrite}) ||
            ahb_data.Hwrite !== apb_data.Pwrite) begin
            has_error = 1;
            $display("[SB] Direction MISMATCH HWRITE=%0b PWRITE=%0b @%0t",
                     ahb_data.Hwrite, apb_data.Pwrite, $time);
        end

        if (ahb_data.Hresp !== 2'b00) begin
            has_error = 1;
            $display("[SB] Mapped HRESP MISMATCH expected=00 actual=%0b @%0t",
                     ahb_data.Hresp, $time);
        end

        if (ahb_data.Hwrite === 1'b1) begin
            if ($isunknown({ahb_data.Hwdata, apb_data.Pwdata}) ||
                ahb_data.Hwdata !== apb_data.Pwdata) begin
                has_error = 1;
                $display("[SB] Write data MISMATCH HWDATA=%0h PWDATA=%0h @%0t",
                         ahb_data.Hwdata, apb_data.Pwdata, $time);
            end

            // Model the AHB write's intended effect, even when an APB
            // mismatch is reported; never use observed APB write data.
            if (ahb_data.Hresp === 2'b00 &&
                !$isunknown({ahb_data.Haddr, ahb_data.Hwdata}))
                reference_memory[ahb_data.Haddr] = ahb_data.Hwdata;

        end else if (ahb_data.Hwrite === 1'b0) begin
            reference_reads++;
            written_before = reference_memory.exists(ahb_data.Haddr);
            if (written_before) begin
                readback_count++;
                expected_read = reference_memory[ahb_data.Haddr];
                $display("[SB_MEM_READBACK] @%0t | Addr=%0h | Expected=%0h | PRDATA=%0h | HRDATA=%0h",
                         $time, ahb_data.Haddr, expected_read, apb_data.Prdata, ahb_data.Hrdata);
            end else begin
                expected_read = expected_initial_word(ahb_data.Haddr);
            end

            if ($isunknown({ahb_data.Hrdata, apb_data.Prdata, expected_read}) ||
                ahb_data.Hrdata !== expected_read ||
                apb_data.Prdata !== expected_read) begin
                has_error = 1;
                reference_mismatch_count++;
                $display("[SB] Reference read MISMATCH address=%0h expected=%0h PRDATA=%0h HRDATA=%0h @%0t",
                         ahb_data.Haddr, expected_read, apb_data.Prdata, ahb_data.Hrdata, $time);
            end
        end

        if (has_error)
            mismatch_count++;

        data_verified_count++;
    endfunction

    // ---------------------------------------------------------------
    // report — prints final summary
    // ---------------------------------------------------------------
    task report();
        bit count_error;
        count_error = 0;
        if (expected_total >= 0 && data_verified_count != expected_total) begin
            count_error = 1;
            $display("[SB] Completion count MISMATCH expected=%0d actual=%0d",
                     expected_total, data_verified_count);
        end
        if (expected_readbacks >= 0 && readback_count != expected_readbacks) begin
            count_error = 1;
            $display("[SB] Readback count MISMATCH expected=%0d actual=%0d",
                     expected_readbacks, readback_count);
        end
        $display("AHB2APB_BRIDGE_SCB_SUMMARY: total=%0d, pass=%0d, fail=%0d",
                 data_verified_count, data_verified_count - mismatch_count, mismatch_count);
        $display("SB_MEMORY_SUMMARY: reads=%0d, readbacks=%0d, reference_fail=%0d",
                 reference_reads, readback_count, reference_mismatch_count);
        if (mismatch_count == 0 && data_verified_count > 0 && !count_error)
            $display("TEST PASSED");
        else
            $display("TEST FAILED!!!");
    endtask

endclass
