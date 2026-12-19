// Single-clock, 32-bit AHB to APB bridge. External interface unchanged.
module Bridge_Top (
    input  wire        Hclk,
    input  wire        Hresetn,
    input  wire        Hwrite,
    input  wire        Hreadyin,
    output wire        Hreadyout,
    input  wire [31:0] Hwdata,
    input  wire [31:0] Haddr,
    input  wire [1:0]  Htrans,
    input  wire [31:0] Prdata,
    output wire        Penable,
    output wire        Pwrite,
    output wire [2:0]  Pselx,
    output wire [31:0] Paddr,
    output wire [31:0] Pwdata,
    output wire [1:0]  Hresp,
    output wire [31:0] Hrdata
);

    wire        valid;
    wire [31:0] Haddr1;
    wire        Hwrite_1d;

    AHB_slave_interface AHBSlave (
        .Hclk(Hclk),
        .Hresetn(Hresetn),
        .Hwrite(Hwrite),
        .Hreadyin(Hreadyin),
        .Hreadyout(Hreadyout),
        .Htrans(Htrans),
        .Haddr(Haddr),
        .valid(valid),
        .Haddr1(Haddr1),
        .Hwrite_1d(Hwrite_1d)
    );

    APB_FSM_Controller APBControl (
        .Hclk(Hclk),
        .Hresetn(Hresetn),
        .Hreadyin(Hreadyin),
        .valid(valid),
        .Haddr(Haddr),
        .Hwrite(Hwrite),
        .Haddr1(Haddr1),
        .Hwrite_1d(Hwrite_1d),
        .Hwdata(Hwdata),
        .Prdata(Prdata),
        .Pwrite(Pwrite),
        .Penable(Penable),
        .Pselx(Pselx),
        .Paddr(Paddr),
        .Pwdata(Pwdata),
        .Hrdata(Hrdata),
        .Hreadyout(Hreadyout),
        .Hresp(Hresp)
    );

endmodule
