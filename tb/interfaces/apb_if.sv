interface apb_if(input bit clk, input logic Hresetn);

    logic [31:0] Paddr;
    logic [31:0] Pwdata;
    logic [31:0] Prdata;
    logic [2:0]  Pselx;
    logic        Penable;
    logic        Pwrite;

    // Reset is a testbench observation of the bridge reset; no DUT port changes.
    clocking apb_drv_cb @(posedge clk);
        default input #1 output #1;
        input Hresetn;
        input Pselx, Penable, Pwrite, Paddr, Pwdata;
        output Prdata;
    endclocking

    clocking apb_mon_cb @(posedge clk);
        default input #1 output #1;
        input Hresetn;
        input Paddr, Pwdata, Prdata, Pselx, Penable, Pwrite;
    endclocking

    modport APB_MCB_MP(clocking apb_drv_cb);
    modport APB_SCB_MP(clocking apb_mon_cb);

endinterface
