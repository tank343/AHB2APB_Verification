// Fixed-latency APB peripheral memory model (all three address regions).
// Write only on ACCESS completion. Return read data during SETUP/ACCESS.
// The model is cleared on bridge reset; unmapped accesses never reach it.
class apb_driver;
    virtual apb_if.APB_MCB_MP vif;
    logic [31:0] memory [bit [31:0]];

    static int drv_data_count = 0;

    function new(virtual apb_if.APB_MCB_MP vif);
        this.vif = vif;
    endfunction

    // Deterministic initial contents for unwritten addresses. Vary upper
    // and lower data ranges to preserve read-data forwarding coverage.
    function automatic logic [31:0] initial_word(input logic [31:0] addr);
        if (addr[2])
            return {16'h0000, addr[17:2]};
        return addr ^ 32'hA5A5_5A5A;
    endfunction

    task run();
        logic [31:0] addr;
        logic [31:0] data;

        forever begin
            @(vif.apb_drv_cb);

            if (vif.apb_drv_cb.Hresetn !== 1'b1) begin
                memory.delete();
                vif.apb_drv_cb.Prdata <= 32'b0;
            end else begin
                if ($isunknown(vif.apb_drv_cb.Pselx))
                    $fatal(1, "[APB_MEM] Unknown PSELx at %0t", $time);

                if (vif.apb_drv_cb.Pselx != 3'b000) begin
                    if (!$onehot(vif.apb_drv_cb.Pselx) ||
                        $isunknown({vif.apb_drv_cb.Paddr,
                                    vif.apb_drv_cb.Pwrite,
                                    vif.apb_drv_cb.Penable}))
                        $fatal(1, "[APB_MEM] Invalid selected APB transfer at %0t", $time);

                    addr = vif.apb_drv_cb.Paddr;

                    if (!vif.apb_drv_cb.Penable) begin
                        // End of SETUP: drive PRDATA before the next
                        // rising edge completes the fixed-latency ACCESS.
                        if (!vif.apb_drv_cb.Pwrite) begin
                            if (memory.exists(addr))
                                data = memory[addr];
                            else
                                data = initial_word(addr);
                            vif.apb_drv_cb.Prdata <= data;
                        end
                    end else begin
                        // End of ACCESS: the write has reached the peripheral.
                        if (vif.apb_drv_cb.Pwrite) begin
                            if ($isunknown(vif.apb_drv_cb.Pwdata))
                                $fatal(1, "[APB_MEM] Unknown write data at %0t", $time);
                            memory[addr] = vif.apb_drv_cb.Pwdata;
                        end
                        drv_data_count++;
                    end
                end
            end
        end
    endtask
endclass
