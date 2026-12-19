// Original APB FSM: Hrishikesh S Nair, Maven Silicon project (25-06-2023).
// Refactored for non-posted, single-outstanding AHB to fixed-latency APB.
// HADDR/HWRITE are the next address phase; Haddr1/Hwrite_1d are the
// accepted transaction. Only the saved request drives the APB side.
module APB_FSM_Controller (
    input  wire        Hclk,
    input  wire        Hresetn,
    input  wire        Hreadyin,
    input  wire        valid,
    input  wire [31:0] Haddr,
    input  wire        Hwrite,
    input  wire [31:0] Haddr1,
    input  wire        Hwrite_1d,
    input  wire [31:0] Hwdata,
    input  wire [31:0] Prdata,
    output wire        Pwrite,
    output wire        Penable,
    output wire [2:0]  Pselx,
    output wire [31:0] Paddr,
    output reg  [31:0] Pwdata,
    output reg  [31:0] Hrdata,
    output wire        Hreadyout,
    output wire [1:0]  Hresp
);

    localparam [2:0] ST_IDLE       = 3'd0,
                     ST_WRITE_DATA = 3'd1,
                     ST_SETUP      = 3'd2,
                     ST_ACCESS     = 3'd3,
                     ST_COMPLETE   = 3'd4,
                     ST_ERR_FIRST  = 3'd5,
                     ST_ERR_LAST   = 3'd6;

    reg [2:0] PRESENT_STATE, NEXT_STATE;

    function [2:0] decode_psel;
        input [31:0] addr;
        begin
            if (addr >= 32'h8000_0000 && addr < 32'h8400_0000)
                decode_psel = 3'b001;
            else if (addr >= 32'h8400_0000 && addr < 32'h8800_0000)
                decode_psel = 3'b010;
            else if (addr >= 32'h8800_0000 && addr < 32'h8C00_0000)
                decode_psel = 3'b100;
            else
                decode_psel = 3'b000;
        end
    endfunction

    // AHB completion is separate from APB ACCESS. A registered HRDATA
    // is already stable before the master samples it in ST_COMPLETE.
    assign Hreadyout = Hresetn &&
                       ((PRESENT_STATE == ST_IDLE) ||
                        (PRESENT_STATE == ST_COMPLETE) ||
                        (PRESENT_STATE == ST_ERR_LAST));
    assign Hresp = Hresetn &&
                   ((PRESENT_STATE == ST_ERR_FIRST) ||
                    (PRESENT_STATE == ST_ERR_LAST)) ? 2'b01 : 2'b00;

    // APB2: exactly one SETUP cycle followed by one ACCESS cycle.
    // No PREADY or PSLVERR inputs in the existing bridge interface.
    assign Paddr   = Haddr1;
    assign Pwrite  = Hwrite_1d;
    assign Pselx   = Hresetn &&
                     ((PRESENT_STATE == ST_SETUP) ||
                      (PRESENT_STATE == ST_ACCESS)) ?
                     decode_psel(Haddr1) : 3'b000;
    assign Penable = Hresetn && (PRESENT_STATE == ST_ACCESS);

    always @(*) begin
        NEXT_STATE = PRESENT_STATE;
        case (PRESENT_STATE)
            // At a completion edge the next address phase can be
            // accepted immediately, including a new burst or ERROR.
            ST_IDLE, ST_COMPLETE, ST_ERR_LAST: begin
                if (Hreadyin) begin
                    if (!valid)
                        NEXT_STATE = ST_IDLE;
                    else if (decode_psel(Haddr) == 3'b000)
                        NEXT_STATE = ST_ERR_FIRST;
                    else if (Hwrite)
                        NEXT_STATE = ST_WRITE_DATA;
                    else
                        NEXT_STATE = ST_SETUP;
                end
            end
            ST_WRITE_DATA: NEXT_STATE = ST_SETUP;
            ST_SETUP:      NEXT_STATE = ST_ACCESS;
            ST_ACCESS:     NEXT_STATE = ST_COMPLETE;
            ST_ERR_FIRST:  NEXT_STATE = ST_ERR_LAST;
            default:       NEXT_STATE = ST_IDLE;
        endcase
    end

    always @(posedge Hclk or negedge Hresetn) begin
        if (!Hresetn) begin
            PRESENT_STATE <= ST_IDLE;
            Pwdata        <= 32'b0;
            Hrdata        <= 32'b0;
        end else begin
            PRESENT_STATE <= NEXT_STATE;

            // AHB write data belongs to the address accepted on the
            // preceding edge; it is available during ST_WRITE_DATA.
            if (PRESENT_STATE == ST_WRITE_DATA)
                Pwdata <= Hwdata;

            // Sample APB read data at the end of ACCESS, never before.
            if ((PRESENT_STATE == ST_ACCESS) && !Hwrite_1d)
                Hrdata <= Prdata;
        end
    end
endmodule
