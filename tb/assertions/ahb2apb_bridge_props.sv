module ahb2apb_bridge_props ();

    localparam logic [1:0]  HTRANS_IDLE   = 2'b00;
    localparam logic [1:0]  HTRANS_BUSY   = 2'b01;
    localparam logic [1:0]  HTRANS_NONSEQ = 2'b10;
    localparam logic [1:0]  HTRANS_SEQ    = 2'b11;

    localparam logic [2:0]  HBURST_SINGLE = 3'b000;
    localparam logic [2:0]  HBURST_INCR   = 3'b001;
    localparam logic [2:0]  HBURST_WRAP4  = 3'b010;
    localparam logic [2:0]  HBURST_INCR4  = 3'b011;
    localparam logic [2:0]  HBURST_WRAP8  = 3'b100;
    localparam logic [2:0]  HBURST_INCR8  = 3'b101;
    localparam logic [2:0]  HBURST_WRAP16 = 3'b110;
    localparam logic [2:0]  HBURST_INCR16 = 3'b111;

    localparam logic [31:0] SLAVE0_START  = 32'h8000_0000;
    localparam logic [31:0] SLAVE0_END    = 32'h83FF_FFFF;
    localparam logic [31:0] SLAVE1_START  = 32'h8400_0000;
    localparam logic [31:0] SLAVE1_END    = 32'h87FF_FFFF;
    localparam logic [31:0] SLAVE2_START  = 32'h8800_0000;
    localparam logic [31:0] SLAVE2_END    = 32'h8BFF_FFFF;

    localparam logic [2:0]  PSEL_NONE     = 3'b000;
    localparam logic [2:0]  PSEL_SLAVE0   = 3'b001;
    localparam logic [2:0]  PSEL_SLAVE1   = 3'b010;
    localparam logic [2:0]  PSEL_SLAVE2   = 3'b100;
  
    // ------------------------------------------------------------------------
    // Internal Signals & Auxiliary Registers
    // ------------------------------------------------------------------------
    reg          assert_off = 0;
    // Set after one sampled, non-reset edge; no sampled function in disable iff.
    bit          checker_history_valid = 0;
    localparam logic [1:0] HRESP_OKAY  = 2'b00;
    localparam logic [1:0] HRESP_ERROR = 2'b01;

    logic        write_val_in_burst;
    logic [31:0] exp_next_haddr;
    logic        check_next_addr_en;
    logic [2:0]  burst_kind;
    logic [21:0] burst_page; // HADDR[31:10], one 1 KiB page

    logic        data_phase_valid;
    logic        data_phase_write;
    logic        data_phase_addr_hit;

    int unsigned out_ahb_addr_cnt;
    int unsigned out_ahb_wdata_cnt;
    int unsigned apb_rdata_ready_cnt;

    wire hready_all    = Bridge_Top.Hreadyout && Bridge_Top.Hreadyin;
    wire ahb_active    = (Bridge_Top.Htrans != HTRANS_IDLE);
    wire ahb_valid_xfr = hready_all && ((Bridge_Top.Htrans == HTRANS_NONSEQ) ||
                                        (Bridge_Top.Htrans == HTRANS_SEQ));
    wire ahb_addr_hit  = (Bridge_Top.Haddr >= SLAVE0_START) &&
                         (Bridge_Top.Haddr <= SLAVE2_END);
    wire apb_xfer_done = (Bridge_Top.Pselx != PSEL_NONE) && Bridge_Top.Penable;
    wire apb_setup     = (Bridge_Top.Pselx != PSEL_NONE) && !Bridge_Top.Penable;
    wire apb_idle      = (Bridge_Top.Pselx === PSEL_NONE) && (Bridge_Top.Penable === 1'b0);
    wire accept_unmapped = ahb_valid_xfr && !ahb_addr_hit;
    wire error_first = (Bridge_Top.Hresp === HRESP_ERROR) && (Bridge_Top.Hreadyout === 1'b0);
    wire error_last  = (Bridge_Top.Hresp === HRESP_ERROR) && (Bridge_Top.Hreadyout === 1'b1);
    wire seq_or_busy = (Bridge_Top.Htrans == HTRANS_SEQ) || (Bridge_Top.Htrans == HTRANS_BUSY);
    // The next address/control may change in response to the first ERROR cycle.
    // This TB holds non-IDLE address/control through normal wait cycles.
    wire normal_addr_wait = ahb_active && !hready_all && (Bridge_Top.Hresp === HRESP_OKAY);
    wire stalled_write = data_phase_valid && data_phase_write && !hready_all;

    // ------------------------------------------------------------------------
    // Helper Function: Tính địa chỉ kế tiếp trong chuỗi Burst (INCRx / WRAPx)
    // ------------------------------------------------------------------------
    function automatic logic [31:0] calc_next_ahb_addr(
        input logic [31:0] curr_addr,
        input logic [2:0]  hburst,
        input logic [2:0]  hsize
    );
        logic [31:0] step;
        logic [31:0] wrap_mask;
        int unsigned beats;

        step = (32'd1 << hsize);

        case (hburst)
            HBURST_WRAP4,  HBURST_INCR4  : beats = 4;
            HBURST_WRAP8,  HBURST_INCR8  : beats = 8;
            HBURST_WRAP16, HBURST_INCR16 : beats = 16;
            default                      : beats = 1;
        endcase

        if ((hburst == HBURST_WRAP4) || (hburst == HBURST_WRAP8) || (hburst == HBURST_WRAP16)) begin
            wrap_mask          = (beats * step) - 1;
            calc_next_ahb_addr = (curr_addr & ~wrap_mask) | ((curr_addr + step) & wrap_mask);
        end else begin
            calc_next_ahb_addr = curr_addr + step;
        end
    endfunction

    // ------------------------------------------------------------------------
    // Auxiliary Sequential Logic
    // ------------------------------------------------------------------------
    // A checker must not track transfers before reset has been initialized.
    // Use a four-state comparison so X/Z reset also clears checker state.
    always @(posedge Bridge_Top.Hclk or negedge Bridge_Top.Hresetn) begin
        if (Bridge_Top.Hresetn !== 1'b1) begin
            checker_history_valid <= 1'b0;
            write_val_in_burst  <= 1'b0;
            exp_next_haddr      <= 32'd0;
            check_next_addr_en  <= 1'b0;
            burst_kind          <= HBURST_SINGLE;
            burst_page          <= '0;
            out_ahb_addr_cnt    <= 0;
            out_ahb_wdata_cnt   <= 0;
            apb_rdata_ready_cnt <= 0;
            data_phase_valid    <= 1'b0;
            data_phase_write    <= 1'b0;
            data_phase_addr_hit <= 1'b0;
        end else begin
            checker_history_valid <= 1'b1;
            // 0. Chốt thông tin Address Phase sang Data Phase mỗi khi bus sẵn sàng
            if (hready_all) begin
                data_phase_valid    <= (Bridge_Top.Htrans == HTRANS_NONSEQ) || (Bridge_Top.Htrans == HTRANS_SEQ);
                data_phase_write    <= Bridge_Top.Hwrite;
                data_phase_addr_hit <= ahb_addr_hit;
            end

            // 1. Lưu HWRITE tại nhịp đầu tiên NONSEQ của Burst
            if (hready_all && (Bridge_Top.Htrans == HTRANS_NONSEQ)) begin
                write_val_in_burst <= Bridge_Top.Hwrite;
            end

            // 2. Track accepted burst context; BUSY does not advance the address.
            // Hburst is a TB-interface control (not a Bridge_Top port).
            if (ahb_valid_xfr) begin
                if (Bridge_Top.Htrans == HTRANS_NONSEQ) begin
                    burst_kind <= top.in0.Hburst;
                    burst_page <= Bridge_Top.Haddr[31:10];
                end
                if (top.in0.Hburst != HBURST_SINGLE) begin
                    exp_next_haddr <= calc_next_ahb_addr(Bridge_Top.Haddr, top.in0.Hburst, 3'b010);
                    check_next_addr_en <= 1'b1;
                end else begin
                    check_next_addr_en <= 1'b0;
                end
            end else if (hready_all && (Bridge_Top.Htrans == HTRANS_IDLE)) begin
                check_next_addr_en <= 1'b0;
            end

            // 3. Đếm giao dịch đang chờ xử lý (outstanding) 
            case ({(ahb_valid_xfr && ahb_addr_hit), apb_xfer_done})
                2'b10 : out_ahb_addr_cnt <= out_ahb_addr_cnt + 1;
                2'b01 : if (out_ahb_addr_cnt > 0) out_ahb_addr_cnt <= out_ahb_addr_cnt - 1;
                default :;
            endcase 

            case ({(ahb_valid_xfr && ahb_addr_hit && Bridge_Top.Hwrite), (apb_xfer_done && Bridge_Top.Pwrite)})
                2'b10 : out_ahb_wdata_cnt <= out_ahb_wdata_cnt + 1;
                2'b01 : if (out_ahb_wdata_cnt > 0) out_ahb_wdata_cnt <= out_ahb_wdata_cnt - 1;
                default :;
            endcase

            case ({(apb_xfer_done && !Bridge_Top.Pwrite),
                   (hready_all && data_phase_valid && !data_phase_write && data_phase_addr_hit)})
                2'b10 : apb_rdata_ready_cnt <= apb_rdata_ready_cnt + 1;
                2'b01 : if (apb_rdata_ready_cnt > 0) apb_rdata_ready_cnt <= apb_rdata_ready_cnt - 1;
                default :;
            endcase
        end
    end
  
    //========================================================================
    // 1. AHB PROTOCOL
    // ========================================================================

    // ------------------------------------------------------------------------
    // 1.0 Accepted address/control must be known. HBURST belongs to the TB interface.
    property p_1_0_known_accepted_control;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        ahb_valid_xfr |-> !$isunknown({Bridge_Top.Haddr, Bridge_Top.Hwrite, top.in0.Hburst});
    endproperty
    a_1_0_known_accepted_control: assert property (p_1_0_known_accepted_control)
        else $error("[SVA 1.0] Unknown address/control at acceptance @%0t", $time);

    // ------------------------------------------------------------------------
    // 1.1.1 HTRANS: Giữ nguyên khi HREADY == 0 (Wait States)
    // ------------------------------------------------------------------------
    property p_1_1_1_htrans_stable_wait;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        normal_addr_wait |=> $stable(Bridge_Top.Htrans);
    endproperty
    a_1_1_1_htrans_stable_wait: assert property(p_1_1_1_htrans_stable_wait)
        else $error ("[SVA 1.1.1] HTRANS thay doi khi Hready=0 tai %0t",$time);
    c_1_1_1_htrans_stable_wait: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (normal_addr_wait) ##1 ($stable(Bridge_Top.Htrans)));
    
  
    // ------------------------------------------------------------------------
    // 1.2.1 HADDR: Giữ nguyên khi HREADY == 0 (trừ khi HTRANS == IDLE)
    // ------------------------------------------------------------------------
    property p_1_2_1_haddr_stable_wait;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off) 
        normal_addr_wait |=> $stable(Bridge_Top.Haddr);
    endproperty
    a_1_2_1_haddr_stable_wait : assert property (p_1_2_1_haddr_stable_wait)
        else $error("[SVA 1.2.1] HADDR thay doi khi HREADY=0 tai %0t", $time);
    c_1_2_1_haddr_stable_wait: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (normal_addr_wait) ##1 ($stable(Bridge_Top.Haddr)));
      
    // ------------------------------------------------------------------------
    // 1.2.2 HADDR: Giữ nguyên khi HREADY == 1 và HTRANS == BUSY
    // ------------------------------------------------------------------------
    property p_1_2_2_haddr_stable_busy;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (hready_all && (Bridge_Top.Htrans==HTRANS_BUSY)) |=> (!seq_or_busy || $stable(Bridge_Top.Haddr));
    endproperty
    a_1_2_2_haddr_stable_busy : assert property (p_1_2_2_haddr_stable_busy)
        else $error("[SVA 1.2.2] HADDR thay doi trong trang thai BUSY tai %0t", $time);
    c_1_2_2_haddr_stable_busy: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (hready_all && (Bridge_Top.Htrans == HTRANS_BUSY)) ##1 (seq_or_busy && $stable(Bridge_Top.Haddr)));
      
    // ------------------------------------------------------------------------
    // 1.2.3 HADDR: Căn chỉnh địa chỉ theo Word (HADDR % 4 == 0)
    // ------------------------------------------------------------------------
    property p_1_2_3_haddr_word_aligned;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        ((Bridge_Top.Htrans==HTRANS_NONSEQ)||(Bridge_Top.Htrans == HTRANS_SEQ))
        |-> (Bridge_Top.Haddr[1:0] == 2'b00);
    endproperty
    a_1_2_3_haddr_word_aligned : assert property (p_1_2_3_haddr_word_aligned)
        else $error("[SVA 1.2.3] HADDR (%0h) khong chia het cho 4 tai %0t", Bridge_Top.Haddr, $time);
    c_1_2_3_haddr_word_aligned: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (((Bridge_Top.Htrans==HTRANS_NONSEQ)||(Bridge_Top.Htrans == HTRANS_SEQ))) && ((Bridge_Top.Haddr[1:0] == 2'b00)));
      
    // ------------------------------------------------------------------------
    // 1.2.4 HADDR: Tính toán địa chỉ kế tiếp trong Burst (INCRx / WRAPx)
    // ------------------------------------------------------------------------
    property p_1_2_4_haddr_burst_calc;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (hready_all && check_next_addr_en && seq_or_busy)
        |-> (Bridge_Top.Haddr == exp_next_haddr);
    endproperty
    a_1_2_4_haddr_burst_calc : assert property (p_1_2_4_haddr_burst_calc)
        else $error("[SVA 1.2.4] Tinh sai dia chi Burst: HADDR=%0h, EXP=%0h tai %0t",
                    Bridge_Top.Haddr, exp_next_haddr, $time);
    c_1_2_4_haddr_burst_calc: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        ((hready_all && check_next_addr_en && seq_or_busy)) && ((Bridge_Top.Haddr == exp_next_haddr)));
      
    // Accepted SEQ/BUSY must belong to a live, non-SINGLE burst.
    property p_1_2_5_burst_context;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (hready_all && seq_or_busy)
        |-> (check_next_addr_en && (top.in0.Hburst == burst_kind) &&
             (burst_kind != HBURST_SINGLE) && (Bridge_Top.Haddr[31:10] == burst_page));
    endproperty
    a_1_2_5_burst_context: assert property (p_1_2_5_burst_context)
        else $error("[SVA 1.2.5] SEQ/BUSY without matching burst context/page @%0t", $time);
    c_1_2_5_burst_context: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        hready_all && seq_or_busy && check_next_addr_en &&
        (top.in0.Hburst == burst_kind) && (burst_kind != HBURST_SINGLE) &&
        (Bridge_Top.Haddr[31:10] == burst_page));

    property p_1_3_5_hburst_stable_wait;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        normal_addr_wait |=> $stable(top.in0.Hburst);
    endproperty
    a_1_3_5_hburst_stable_wait: assert property (p_1_3_5_hburst_stable_wait)
        else $error("[SVA 1.3.5] HBURST changes during normal wait @%0t", $time);
    c_1_3_5_hburst_stable_wait: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        normal_addr_wait ##1 $stable(top.in0.Hburst));

    // ------------------------------------------------------------------------
    // 1.3.1 HWRITE: Giữ nguyên khi HREADY == 0
    // ------------------------------------------------------------------------
    property p_1_3_1_hwrite_stable_wait;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        normal_addr_wait |=> $stable(Bridge_Top.Hwrite);
    endproperty
    a_1_3_1_hwrite_stable_wait : assert property (p_1_3_1_hwrite_stable_wait)
        else $error("[SVA 1.3.1] HWRITE thay doi khi HREADY=0 tai %0t", $time);
    c_1_3_1_hwrite_stable_wait: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (normal_addr_wait) ##1 ($stable(Bridge_Top.Hwrite)));
      
    // ------------------------------------------------------------------------
    // 1.3.2 & 1.3.3 HWRITE: Giữ nguyên khi HREADY == 1 và HTRANS == BUSY
    // ------------------------------------------------------------------------
    property p_1_3_2_hwrite_stable_busy;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (hready_all && (Bridge_Top.Htrans == HTRANS_BUSY)) |=> (!seq_or_busy || $stable(Bridge_Top.Hwrite));
    endproperty
    a_1_3_2_hwrite_stable_busy : assert property (p_1_3_2_hwrite_stable_busy)
        else $error("[SVA 1.3.2] HWRITE thay doi trong trang thai BUSY tai %0t", $time);
    c_1_3_2_hwrite_stable_busy: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (hready_all && (Bridge_Top.Htrans == HTRANS_BUSY)) ##1 (seq_or_busy && $stable(Bridge_Top.Hwrite)));
      
    // ------------------------------------------------------------------------
    // 1.3.4 HWRITE: Giữ nguyên suốt một chuỗi Burst
    // ------------------------------------------------------------------------
    property p_1_3_4_hwrite_same_in_burst;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (hready_all && check_next_addr_en && seq_or_busy)
        |-> (Bridge_Top.Hwrite == write_val_in_burst);
    endproperty
    a_1_3_4_hwrite_same_in_burst : assert property (p_1_3_4_hwrite_same_in_burst)
        else $error("[SVA 1.3.4] HWRITE thay doi giua chung trong Burst tai %0t", $time);
    c_1_3_4_hwrite_same_in_burst: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        ((hready_all && check_next_addr_en && seq_or_busy)) && ((Bridge_Top.Hwrite == write_val_in_burst)));

    // ------------------------------------------------------------------------
    // 1.4.1 HWDATA: Giữ nguyên khi HREADY == 0
    // ------------------------------------------------------------------------
    property p_1_4_1_hwdata_stable_wait;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        stalled_write |=> $stable(Bridge_Top.Hwdata);
    endproperty
    a_1_4_1_hwdata_stable_wait : assert property (p_1_4_1_hwdata_stable_wait)
        else $error("[SVA 1.4.1] HWDATA thay doi khi HREADY=0 tai %0t", $time);
    c_1_4_1_hwdata_stable_wait: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (stalled_write) ##1 ($stable(Bridge_Top.Hwdata)));

    // 1.4.2 BUSY is an address-phase type, not a data phase.
    // The preceding WRITE can be stalled while BUSY is on HTRANS. Its
    // HWDATA is already checked by 1.4.1; no requirement after completing it.
    c_1_4_2_busy_overlaps_stalled_write: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (stalled_write && (Bridge_Top.Htrans == HTRANS_BUSY)) ##1
        $stable(Bridge_Top.Hwdata));

    // ------------------------------------------------------------------------
    // 1.6: exact ERROR timing for each accepted unmapped address.
    // Scope: this bridge's fixed-latency two-cycle ERROR, not HRESP edges.
    // ------------------------------------------------------------------------
    property p_1_6_two_cycle_error_resp;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        accept_unmapped |=> (error_first && apb_idle) ##1 (error_last && apb_idle);
    endproperty
    a_1_6_two_cycle_error_resp: assert property (p_1_6_two_cycle_error_resp)
        else $error("[SVA 1.6] Accepted unmapped beat missing exact two-cycle ERROR @%0t", $time);
    c_1_6_two_cycle_error_resp: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        accept_unmapped ##1 (error_first && apb_idle) ##1 (error_last && apb_idle));

    // Reverse direction: prevent spontaneous, repeated-first or orphan ERROR.
    property p_1_6a_first_has_request;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        error_first |-> (checker_history_valid && $past(accept_unmapped));
    endproperty
    a_1_6a_first_has_request: assert property (p_1_6a_first_has_request)
        else $error("[SVA 1.6a] First ERROR without preceding unmapped acceptance @%0t", $time);

    property p_1_6b_last_has_first;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        error_last |-> (checker_history_valid &&
            ($past(error_first) || $past(error_last && !hready_all)));
    endproperty
    a_1_6b_last_has_first: assert property (p_1_6b_last_has_first)
        else $error("[SVA 1.6b] Final ERROR without first ERROR or held completion @%0t", $time);

    property p_1_6c_unmapped_no_apb;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (data_phase_valid && !data_phase_addr_hit) |-> apb_idle;
    endproperty
    a_1_6c_unmapped_no_apb: assert property (p_1_6c_unmapped_no_apb)
        else $error("[SVA 1.6c] Unmapped AHB data phase selects APB @%0t", $time);

    property p_1_6d_error_owner;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (Bridge_Top.Hresp === HRESP_ERROR)
        |-> (data_phase_valid && !data_phase_addr_hit && apb_idle);
    endproperty
    a_1_6d_error_owner: assert property (p_1_6d_error_owner)
        else $error("[SVA 1.6d] ERROR without an unmapped outstanding beat @%0t", $time);

    property p_1_6e_completion_response;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (hready_all && data_phase_valid)
        |-> (Bridge_Top.Hresp === (data_phase_addr_hit ? HRESP_OKAY : HRESP_ERROR));
    endproperty
    a_1_6e_completion_response: assert property (p_1_6e_completion_response)
        else $error("[SVA 1.6e] Completion response inconsistent with accepted address @%0t", $time);

    property p_1_6f_legal_response;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        ((Bridge_Top.Hresp === HRESP_OKAY) || (Bridge_Top.Hresp === HRESP_ERROR));
    endproperty
    a_1_6f_legal_response: assert property (p_1_6f_legal_response)
        else $error("[SVA 1.6f] Unsupported/unknown HRESP @%0t", $time);

    // Hold a final ERROR if global HREADY is not yet allowing completion.
    property p_1_6g_error_last_hold;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (error_last && !hready_all) |=> (error_last && apb_idle);
    endproperty
    a_1_6g_error_last_hold: assert property (p_1_6g_error_last_hold)
        else $error("[SVA 1.6g] ERROR completion lost while HREADYIN low @%0t", $time);

    // Each event cover below has a non-vacuous, transaction-specific meaning.
    c_1_6_error_accepted: cover property (@(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off) accept_unmapped);
    c_1_6_error_unmapped_low: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        accept_unmapped && (Bridge_Top.Haddr < SLAVE0_START));
    c_1_6_error_unmapped_high: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        accept_unmapped && (Bridge_Top.Haddr > SLAVE2_END));
    c_1_6_error_first: cover property (@(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off) error_first);
    c_1_6_error_completed: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        error_last && hready_all && data_phase_valid && !data_phase_addr_hit);
    c_1_6_consecutive_error: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (error_last && hready_all && accept_unmapped) ##1
        (error_first && apb_idle) ##1 (error_last && apb_idle));
    c_1_6_error_last_stall: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (error_last && !hready_all) ##1 (error_last && apb_idle));

    // ========================================================================
    // 2. APB PROTOCOL
    // ========================================================================

    // 2.0 APB control must be known, one-hot-or-zero, and selected in ACCESS.
    property p_2_0_apb_control;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (!$isunknown({Bridge_Top.Pselx, Bridge_Top.Penable}) &&
         $onehot0(Bridge_Top.Pselx) &&
         (!Bridge_Top.Penable || Bridge_Top.Pselx != PSEL_NONE));
    endproperty
    a_2_0_apb_control: assert property (p_2_0_apb_control)
        else $error("[SVA 2.0] Invalid PSEL/PENABLE combination @%0t", $time);

    // ------------------------------------------------------------------------
    // 2.1 SETUP Phase: PSEL != 0 && PENABLE == 0 |=> PENABLE == 1
    // ------------------------------------------------------------------------
    property p_2_1_apb_setup_to_access;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        ((Bridge_Top.Pselx != PSEL_NONE) && !Bridge_Top.Penable)
        |=> ((Bridge_Top.Pselx != PSEL_NONE) && Bridge_Top.Penable);
    endproperty
    a_2_1_apb_setup_to_access : assert property (p_2_1_apb_setup_to_access)
        else $error("[SVA 2.1] PENABLE khong len 1 sau pha SETUP tai %0t", $time);
    c_2_1_apb_setup_to_access: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (((Bridge_Top.Pselx != PSEL_NONE) && !Bridge_Top.Penable)) ##1 (((Bridge_Top.Pselx != PSEL_NONE) && Bridge_Top.Penable)));

    // ------------------------------------------------------------------------
    // 2.2 ACCESS Phase: PWRITE, PSEL, PADDR, PWDATA giữ nguyên từ pha SETUP
    // ------------------------------------------------------------------------
    property p_2_2_apb_access_signals_stable;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        ((Bridge_Top.Pselx != PSEL_NONE) && Bridge_Top.Penable)
        |-> (checker_history_valid && $past(apb_setup) &&
             $stable(Bridge_Top.Pwrite) &&
             $stable(Bridge_Top.Pselx)  &&
             $stable(Bridge_Top.Paddr)  &&
             (!Bridge_Top.Pwrite || $stable(Bridge_Top.Pwdata)));
    endproperty
    a_2_2_apb_access_signals_stable : assert property (p_2_2_apb_access_signals_stable)
        else $error("[SVA 2.2] Missing preceding SETUP or unstable PWRITE/PSEL/PADDR/PWDATA tai %0t", $time);
    c_2_2_apb_access_signals_stable: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (((Bridge_Top.Pselx != PSEL_NONE) && Bridge_Top.Penable)) && ((checker_history_valid && $past(apb_setup) &&
             $stable(Bridge_Top.Pwrite) &&
             $stable(Bridge_Top.Pselx)  &&
             $stable(Bridge_Top.Paddr)  &&
             (!Bridge_Top.Pwrite || $stable(Bridge_Top.Pwdata)))));

    // APB2 in this project: ACCESS lasts exactly one cycle (no PREADY port).
    property p_2_2a_apb_access_ends;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        apb_xfer_done |=> (Bridge_Top.Penable === 1'b0);
    endproperty
    a_2_2a_apb_access_ends: assert property (p_2_2a_apb_access_ends)
        else $error("[SVA 2.2a] Fixed-latency ACCESS longer than one cycle @%0t", $time);
    c_2_2a_apb_access_ends: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        apb_xfer_done ##1 (Bridge_Top.Penable === 1'b0));

    // ------------------------------------------------------------------------
    // 2.3.2 PADDR: Căn chỉnh địa chỉ theo Word (PADDR % 4 == 0)
    // ------------------------------------------------------------------------
    property p_2_3_2_paddr_word_aligned;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (Bridge_Top.Pselx != PSEL_NONE) |-> (Bridge_Top.Paddr[1:0] == 2'b00);
    endproperty
    a_2_3_2_paddr_word_aligned : assert property (p_2_3_2_paddr_word_aligned)
        else $error("[SVA 2.3.2] PADDR (%0h) khong chia het cho 4 tai %0t", Bridge_Top.Paddr, $time);
    c_2_3_2_paddr_word_aligned: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        ((Bridge_Top.Pselx != PSEL_NONE)) && ((Bridge_Top.Paddr[1:0] == 2'b00)));

    // ------------------------------------------------------------------------
    // 2.6.1 PSELx: Ánh xạ đúng với dải địa chỉ PADDR của 3 Slave
    // ------------------------------------------------------------------------
    property p_2_6_1_pselx_corresponds_paddr;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (Bridge_Top.Pselx != PSEL_NONE) |-> (
            ((Bridge_Top.Paddr >= SLAVE0_START) && (Bridge_Top.Paddr <= SLAVE0_END) && (Bridge_Top.Pselx == PSEL_SLAVE0)) ||
            ((Bridge_Top.Paddr >= SLAVE1_START) && (Bridge_Top.Paddr <= SLAVE1_END) && (Bridge_Top.Pselx == PSEL_SLAVE1)) ||
            ((Bridge_Top.Paddr >= SLAVE2_START) && (Bridge_Top.Paddr <= SLAVE2_END) && (Bridge_Top.Pselx == PSEL_SLAVE2))
        );
    endproperty
    a_2_6_1_pselx_corresponds_paddr : assert property (p_2_6_1_pselx_corresponds_paddr)
        else $error("[SVA 2.6.1] PSELx (%0b) khong khop voi PADDR (%0h) tai %0t",
                    Bridge_Top.Pselx, Bridge_Top.Paddr, $time);
    c_2_6_1_pselx_corresponds_paddr: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        ((Bridge_Top.Pselx != PSEL_NONE)) && ((
            ((Bridge_Top.Paddr >= SLAVE0_START) && (Bridge_Top.Paddr <= SLAVE0_END) && (Bridge_Top.Pselx == PSEL_SLAVE0)) ||
            ((Bridge_Top.Paddr >= SLAVE1_START) && (Bridge_Top.Paddr <= SLAVE1_END) && (Bridge_Top.Pselx == PSEL_SLAVE1)) ||
            ((Bridge_Top.Paddr >= SLAVE2_START) && (Bridge_Top.Paddr <= SLAVE2_END) && (Bridge_Top.Pselx == PSEL_SLAVE2))
        )));

    // ========================================================================
    // 3. CORRELATION BETWEEN INTERFACES
    // ========================================================================

    // ------------------------------------------------------------------------
    // 3.1 Không có outstanding AHB address -> PSELx == 0 && PENABLE == 0
    // ------------------------------------------------------------------------
    property p_3_1_no_outstanding_ahb_addr;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (checker_history_valid && (out_ahb_addr_cnt == 0))
        |-> ((Bridge_Top.Pselx == PSEL_NONE) && (Bridge_Top.Penable == 1'b0));
    endproperty
    a_3_1_no_outstanding_ahb_addr : assert property (p_3_1_no_outstanding_ahb_addr)
        else $error("[SVA 3.1] APB hoat dong khi khong co outstanding AHB address tai %0t", $time);
    // Cover actual owned APB transfers, not idle cycles where no request exists.
    c_3_1_owned_apb_access: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        checker_history_valid && apb_xfer_done && (out_ahb_addr_cnt > 0));

    // ------------------------------------------------------------------------
    // 3.2 Không có outstanding AHB write data -> ~(PSELx != 0 && PWRITE == 1)
    // ------------------------------------------------------------------------
    property p_3_2_no_outstanding_ahb_wdata;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (checker_history_valid && (out_ahb_wdata_cnt == 0))
        |-> !((Bridge_Top.Pselx != PSEL_NONE) && (Bridge_Top.Pwrite == 1'b1));
    endproperty
    a_3_2_no_outstanding_ahb_wdata : assert property (p_3_2_no_outstanding_ahb_wdata)
        else $error("[SVA 3.2] APB ghi du lieu khi khong co outstanding AHB write data tai %0t", $time);
    c_3_2_owned_apb_write: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        checker_history_valid && apb_xfer_done && Bridge_Top.Pwrite && (out_ahb_wdata_cnt > 0));

    // ------------------------------------------------------------------------
    // 3.3 Không có APB read data sẵn sàng -> Không chốt AHB Read ở Data Phase
    // ------------------------------------------------------------------------
    property p_3_3_no_outstanding_apb_rdata;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (checker_history_valid && (apb_rdata_ready_cnt == 0))
        |-> !(hready_all && data_phase_valid && !data_phase_write && data_phase_addr_hit);
    endproperty
    a_3_3_no_outstanding_apb_rdata : assert property (p_3_3_no_outstanding_apb_rdata)
        else $error("[SVA 3.3] AHB chot Read Data khi chua co du lieu doc xong tu APB tai %0t", $time);
    c_3_3_read_data_available: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        checker_history_valid && hready_all && data_phase_valid &&
        !data_phase_write && data_phase_addr_hit && (apb_rdata_ready_cnt > 0));

    // A mapped WRITE must have consumed its APB WRITE before AHB completion.
    property p_3_4_write_committed;
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        (checker_history_valid && hready_all && data_phase_valid &&
         data_phase_write && data_phase_addr_hit) |-> (out_ahb_wdata_cnt == 0);
    endproperty
    a_3_4_write_committed: assert property (p_3_4_write_committed)
        else $error("[SVA 3.4] AHB WRITE completes before APB WRITE @%0t", $time);
    c_3_4_write_committed: cover property (
        @(posedge Bridge_Top.Hclk) disable iff ((Bridge_Top.Hresetn !== 1'b1) || assert_off)
        checker_history_valid && hready_all && data_phase_valid &&
        data_phase_write && data_phase_addr_hit && (out_ahb_wdata_cnt == 0));

endmodule

bind Bridge_Top ahb2apb_bridge_props ahb2apb_bridge_props_inst ();