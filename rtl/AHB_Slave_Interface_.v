// AHB address-phase frontend. The bridge has one outstanding data phase.
// Only an accepted NONSEQ/SEQ beat may change the saved address/control.
module AHB_slave_interface (
    input  wire        Hclk,
    input  wire        Hresetn,
    input  wire        Hwrite,
    input  wire        Hreadyin,
    input  wire        Hreadyout,
    input  wire [1:0]  Htrans,
    input  wire [31:0] Haddr,
    output wire        valid,
    output reg  [31:0] Haddr1,
    output reg         Hwrite_1d
);

    // valid denotes acceptance, not merely a request on the bus.
    // Include unmapped addresses: the controller must respond ERROR.
    assign valid = Hresetn && Hreadyin && Hreadyout && Htrans[1];

    always @(posedge Hclk or negedge Hresetn) begin
        if (!Hresetn) begin
            Haddr1    <= 32'b0;
            Hwrite_1d <= 1'b0;
        end else if (valid) begin
            Haddr1    <= Haddr;
            Hwrite_1d <= Hwrite;
        end
    end
endmodule
