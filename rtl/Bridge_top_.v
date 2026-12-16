module Bridge_Top(Hclk,Hresetn,Hwrite,Hreadyin,Hreadyout,Hwdata,Haddr,Htrans,Prdata,Penable,Pwrite,Pselx,Paddr,Pwdata,Hresp,Hrdata);

    input Hclk,Hresetn,Hwrite,Hreadyin;
    input [31:0] Hwdata,Haddr,Prdata;
    input[1:0] Htrans;
    output Penable,Pwrite,Hreadyout;
    output [1:0] Hresp;
    output [2:0] Pselx;
    output [31:0] Paddr,Pwdata;
    output [31:0] Hrdata;

    ///////////////////////////////////////////////////////////////INTERMEDIATE SIGNALS

    wire valid;
    wire [31:0] Haddr1,Haddr2,Hwdata1,Hwdata2;
    wire Hwrite_1d,Hwrite_2d;
    wire data_outstanding_num;
    wire [1:0] addr_outstanding_num;

    /////////////////////////////////////////////////////////////// ERROR RESPONSE
    // Truy cap ngoai 0x8000_0000 - 0x8BFF_FFFF: tra ERROR 2 chu ky theo chuan AHB.
    //   Chu ky 1: Hresp = ERROR, Hreadyout = 0
    //   Chu ky 2: Hresp = ERROR, Hreadyout = 1
    // Neu APB con dang xu ly giao dich truoc do thi chen wait state (OKAY) cho xong.

    localparam ERR_NONE = 2'b00, ERR_PEND = 2'b01, ERR_LAST = 2'b10;

    reg  [1:0] err_state;
    wire       fsm_ready, fsm_idle;

    wire bad_access = Hreadyin && Hreadyout && Htrans[1] &&
                      !(Haddr >= 32'h8000_0000 && Haddr < 32'h8C00_0000);
    wire err_first  = (err_state == ERR_PEND) && fsm_idle && fsm_ready;
    wire fsm_valid  = valid && (err_state != ERR_PEND);

    always @(posedge Hclk or negedge Hresetn) begin
        if (!Hresetn)
            err_state <= ERR_NONE;
        else if (bad_access)
            err_state <= ERR_PEND;
        else if (err_first)
            err_state <= ERR_LAST;
        else if (err_state == ERR_LAST)
            err_state <= ERR_NONE;
    end

    assign Hreadyout = (err_state == ERR_PEND) ? 1'b0 :
                       (err_state == ERR_LAST) ? 1'b1 : fsm_ready;
    assign Hresp     = (err_first || err_state == ERR_LAST) ? 2'b01 : 2'b00;

    /////////////////////////////////////////////////////////////// MODULE INSTANTIATIONS


    AHB_slave_interface AHBSlave (Hclk,Hresetn,Hwrite,Hreadyin,Hreadyout,Htrans,Haddr,Hwdata,Prdata,valid,Haddr1,Haddr2,Hwdata1,Hwdata2,Hrdata,Hwrite_1d,Hwrite_2d, , data_outstanding_num, addr_outstanding_num);

    APB_FSM_Controller APBControl ( Hclk,Hresetn,fsm_valid,data_outstanding_num,addr_outstanding_num,Haddr1,Haddr2,Hwdata1,Hwdata2,Prdata,Hwrite,Haddr,Hwdata,Hwrite_1d,Hwrite_2d,Pwrite,Penable,Pselx,Paddr,Pwdata,fsm_ready,fsm_idle);


endmodule
