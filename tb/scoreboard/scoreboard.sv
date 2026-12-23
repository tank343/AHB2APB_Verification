// Scoreboard
// Converted from UVM: uses mailboxes instead of TLM analysis FIFOs.
// Compares AHB and APB transactions; includes functional coverage.

class scoreboard;

    mailbox #(ahb_trans_item) fifo_ahb;
    mailbox #(apb_trans_item) fifo_apb;
    mailbox #(ahb_expected_beat_t) fifo_expected;
    mailbox #(ahb_observation_t) fifo_observed;

    // R02: ordered generator intent matched at AHB address acceptance. Keep
    // the record until the independently observed completion or reset abort.
    // obs_id is assigned by the monitor, not a DUT signal or generator tag.
    ahb_expected_beat_t r02_inflight [int unsigned];
    int unsigned r02_accepted = 0;
    int unsigned r02_completed = 0;
    int unsigned r02_aborted = 0;
    int unsigned r02_addr_checked = 0;
    int unsigned r02_write_checked = 0;
    int unsigned r02_resp_checked = 0;
    int unsigned r02_addr_mismatch = 0;
    int unsigned r02_write_mismatch = 0;
    int unsigned r02_resp_mismatch = 0;
    int unsigned r02_unexpected_accept = 0;
    int unsigned r02_orphan_terminal = 0;
    int unsigned r02_event_error = 0;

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
                 virtual ahb_if.AHB_SCB_MP reset_vif,
                 mailbox #(ahb_expected_beat_t) fifo_expected,
                 mailbox #(ahb_observation_t) fifo_observed);
        this.fifo_ahb = fifo_ahb;
        this.fifo_apb = fifo_apb;
        this.reset_vif = reset_vif;
        this.fifo_expected = fifo_expected;
        this.fifo_observed = fifo_observed;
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
            run_r02();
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
    // R02 independent intent ledger (separate from legacy APB pairing)
    // ---------------------------------------------------------------
    function automatic logic [1:0] r02_expected_resp(input logic [31:0] addr);
        if (addr >= 32'h8000_0000 && addr <= 32'h8BFF_FFFF)
            return 2'b00;
        return 2'b01;
    endfunction

    task run_r02();
        ahb_observation_t obs;
        ahb_expected_beat_t expected_beat;
        logic [1:0] expected_resp;
        forever begin
            fifo_observed.get(obs);
            case (obs.kind)
                R02_ADDR_ACCEPT: begin
                    r02_accepted++;
                    // Observed IDs must increase at accepted addresses.
                    if (obs.obs_id !== r02_accepted ||
                        r02_inflight.exists(obs.obs_id)) begin
                        r02_event_error++;
                        $display("[R02_EVENT_MISMATCH] invalid accept obs_id=%0d count=%0d @%0t",
                                 obs.obs_id, r02_accepted, $time);
                    end else if (!fifo_expected.try_get(expected_beat)) begin
                        // Expected records are published before bus driving.
                        // Never block waiting for a later expected beat.
                        r02_unexpected_accept++;
                        $display("[R02_UNEXPECTED_ACCEPT] obs_id=%0d addr=%08h @%0t",
                                 obs.obs_id, obs.addr, $time);
                    end else begin
                        r02_addr_checked++;
                        r02_inflight[obs.obs_id] = expected_beat;
                        if ($isunknown({expected_beat.addr, expected_beat.write,
                                        expected_beat.trans, expected_beat.burst,
                                        obs.addr, obs.write, obs.trans, obs.burst}) ||
                            expected_beat.seq_id !== obs.obs_id ||
                            expected_beat.addr   !== obs.addr ||
                            expected_beat.write  !== obs.write ||
                            expected_beat.trans  !== obs.trans ||
                            expected_beat.burst  !== obs.burst) begin
                            r02_addr_mismatch++;
                            $display("[R02_ADDR_MISMATCH] exp_id=%0d obs_id=%0d addr exp=%08h act=%08h HWRITE exp=%b act=%b HTRANS exp=%b act=%b HBURST exp=%b act=%b @%0t",
                                     expected_beat.seq_id, obs.obs_id,
                                     expected_beat.addr, obs.addr,
                                     expected_beat.write, obs.write,
                                     expected_beat.trans, obs.trans,
                                     expected_beat.burst, obs.burst, $time);
                        end
                    end
                end

                R02_DATA_COMPLETE: begin
                    r02_completed++;
                    if (!r02_inflight.exists(obs.obs_id)) begin
                        r02_orphan_terminal++;
                        $display("[R02_ORPHAN_COMPLETE] obs_id=%0d @%0t",
                                 obs.obs_id, $time);
                    end else begin
                        expected_beat = r02_inflight[obs.obs_id];
                        expected_resp = r02_expected_resp(expected_beat.addr);
                        r02_resp_checked++;
                        if (obs.resp !== expected_resp) begin
                            r02_resp_mismatch++;
                            $display("[R02_RESP_MISMATCH] exp_id=%0d addr=%08h exp=%b act=%b @%0t",
                                     expected_beat.seq_id, expected_beat.addr,
                                     expected_resp, obs.resp, $time);
                        end

                        // Check the actual data phase of a successful mapped
                        // WRITE. READ data remains checked by reference_memory;
                        // ERROR/aborted beats do not commit a successful WRITE.
                        if (expected_beat.write === 1'b1 &&
                            expected_resp === 2'b00 && obs.resp === 2'b00 &&
                            obs.write === 1'b1) begin
                            r02_write_checked++;
                            if ($isunknown({expected_beat.wdata, obs.wdata}) ||
                                expected_beat.wdata !== obs.wdata) begin
                                r02_write_mismatch++;
                                $display("[R02_WDATA_MISMATCH] exp_id=%0d addr=%08h exp=%08h act=%08h @%0t",
                                         expected_beat.seq_id, expected_beat.addr,
                                         expected_beat.wdata, obs.wdata, $time);
                            end
                        end
                        r02_inflight.delete(obs.obs_id);
                    end
                end

                R02_RESET_ABORT: begin
                    r02_aborted++;
                    if (!r02_inflight.exists(obs.obs_id)) begin
                        r02_orphan_terminal++;
                        $display("[R02_ORPHAN_ABORT] obs_id=%0d @%0t",
                                 obs.obs_id, $time);
                    end else begin
                        expected_beat = r02_inflight[obs.obs_id];
                        $display("[R02_ABORT] exp_id=%0d obs_id=%0d addr=%08h @%0t",
                                 expected_beat.seq_id, obs.obs_id,
                                 expected_beat.addr, $time);
                        r02_inflight.delete(obs.obs_id);
                    end
                end

                default: begin
                    r02_event_error++;
                    $display("[R02_EVENT_MISMATCH] unknown kind=%b @%0t", obs.kind, $time);
                end
            endcase
        end
    endtask

    task report_r02(input int unsigned generated_valid,
                    input int unsigned published,
                    input int unsigned mon_accepted,
                    input int unsigned mon_completed,
                    input int unsigned mon_aborted,
                    output bit r02_ok);
        bit counts_ok;
        counts_ok = (generated_valid > 0 &&
                     published == generated_valid &&
                     r02_addr_checked == published &&
                     r02_accepted == published &&
                     r02_accepted == mon_accepted &&
                     r02_completed == mon_completed &&
                     r02_aborted == mon_aborted &&
                     r02_accepted == r02_completed + r02_aborted &&
                     r02_resp_checked == r02_completed &&
                     fifo_expected.num() == 0 &&
                     fifo_observed.num() == 0 &&
                     r02_inflight.num() == 0);

        $display("[R02_LEDGER] expected=%0d accepted=%0d completed=%0d aborted=%0d expected_fifo=%0d event_fifo=%0d inflight=%0d",
                 published, r02_accepted, r02_completed, r02_aborted,
                 fifo_expected.num(), fifo_observed.num(), r02_inflight.num());
        $display("[R02_CHECK] addr_checked=%0d write_checked=%0d resp_checked=%0d addr_mismatch=%0d write_mismatch=%0d resp_mismatch=%0d unexpected_accept=%0d orphan_terminal=%0d event_error=%0d",
                 r02_addr_checked, r02_write_checked, r02_resp_checked,
                 r02_addr_mismatch, r02_write_mismatch, r02_resp_mismatch,
                 r02_unexpected_accept, r02_orphan_terminal, r02_event_error);

        if (!counts_ok)
            $display("[R02_COUNT_MISMATCH] generated=%0d published=%0d monitor accepted=%0d completed=%0d aborted=%0d",
                     generated_valid, published, mon_accepted, mon_completed, mon_aborted);

        r02_ok = counts_ok && r02_addr_mismatch == 0 &&
                 r02_write_mismatch == 0 && r02_resp_mismatch == 0 &&
                 r02_unexpected_accept == 0 && r02_orphan_terminal == 0 &&
                 r02_event_error == 0;
        if (r02_ok)
            $display("[R02_RESULT] PASS");
        else
            $display("[R02_RESULT] FAIL");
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
    task report(input bit r02_ok);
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
        if (mismatch_count == 0 && data_verified_count > 0 && !count_error && r02_ok)
            $display("TEST PASSED");
        else
            $display("TEST FAILED!!!");
    endtask

endclass
