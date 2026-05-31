`timescale 1ns/1ps

module tb_apb_mux;

    localparam ADDR_WIDTH = 32;
    localparam DATA_WIDTH = 32;
    localparam STRB_WIDTH = DATA_WIDTH / 8;
    localparam SLAVE_NUM  = 4;

    reg                   pclk_i;
    reg                   presetn_i;
    reg  [ADDR_WIDTH-1:0] master_paddr_i;
    reg                   master_psel_i;
    reg                   master_penable_i;
    reg                   master_pwrite_i;
    reg  [DATA_WIDTH-1:0] master_pwdata_i;
    reg  [STRB_WIDTH-1:0] master_pstrb_i;
    reg  [2:0]            master_pprot_i;
    wire [DATA_WIDTH-1:0] master_prdata_o;
    wire                  master_pready_o;
    wire                  master_pslverr_o;

    wire [SLAVE_NUM*ADDR_WIDTH-1:0] paddr_o;
    wire [SLAVE_NUM-1:0]            psel_o;
    wire [SLAVE_NUM-1:0]            penable_o;
    wire [SLAVE_NUM-1:0]            pwrite_o;
    wire [SLAVE_NUM*DATA_WIDTH-1:0] pwdata_o;
    wire [SLAVE_NUM*STRB_WIDTH-1:0] pstrb_o;
    wire [SLAVE_NUM*3-1:0]          pprot_o;
    reg  [SLAVE_NUM*DATA_WIDTH-1:0] prdata_i;
    reg  [SLAVE_NUM-1:0]            pready_i;
    reg  [SLAVE_NUM-1:0]            pslverr_i;

    integer errors;

    apb_mux #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .DATA_WIDTH(DATA_WIDTH),
        .SLAVE_NUM(SLAVE_NUM),
        .SLAVE_BASE_ADDR({
            32'h0000_3000,
            32'h0000_2000,
            32'h0000_1000,
            32'h0000_0000
        }),
        .SLAVE_ADDR_MASK({
            32'hFFFF_F000,
            32'hFFFF_F000,
            32'hFFFF_F000,
            32'hFFFF_F000
        })
    ) dut (
        .pclk_i(pclk_i),
        .presetn_i(presetn_i),
        .master_paddr_i(master_paddr_i),
        .master_psel_i(master_psel_i),
        .master_penable_i(master_penable_i),
        .master_pwrite_i(master_pwrite_i),
        .master_pwdata_i(master_pwdata_i),
        .master_pstrb_i(master_pstrb_i),
        .master_pprot_i(master_pprot_i),
        .master_prdata_o(master_prdata_o),
        .master_pready_o(master_pready_o),
        .master_pslverr_o(master_pslverr_o),
        .paddr_o(paddr_o),
        .psel_o(psel_o),
        .penable_o(penable_o),
        .pwrite_o(pwrite_o),
        .pwdata_o(pwdata_o),
        .pstrb_o(pstrb_o),
        .pprot_o(pprot_o),
        .prdata_i(prdata_i),
        .pready_i(pready_i),
        .pslverr_i(pslverr_i)
    );

    always #5 pclk_i = ~pclk_i;

    task check;
        input condition;
        input [8*80-1:0] message;
        begin
            if (!condition) begin
                $display("FAIL: %0s", message);
                errors = errors + 1;
            end
        end
    endtask

    task drive_idle;
        begin
            master_paddr_i   = {ADDR_WIDTH{1'b0}};
            master_psel_i    = 1'b0;
            master_penable_i = 1'b0;
            master_pwrite_i  = 1'b0;
            master_pwdata_i  = {DATA_WIDTH{1'b0}};
            master_pstrb_i   = {STRB_WIDTH{1'b0}};
            master_pprot_i   = 3'b000;
        end
    endtask

    task start_setup;
        input [ADDR_WIDTH-1:0] addr;
        input                  write;
        input [DATA_WIDTH-1:0] data;
        input [STRB_WIDTH-1:0] strb;
        input [2:0]            prot;
        begin
            @(negedge pclk_i);
            master_paddr_i   = addr;
            master_psel_i    = 1'b1;
            master_penable_i = 1'b0;
            master_pwrite_i  = write;
            master_pwdata_i  = data;
            master_pstrb_i   = strb;
            master_pprot_i   = prot;
        end
    endtask

    task start_access;
        begin
            @(negedge pclk_i);
            master_penable_i = 1'b1;
        end
    endtask

    task end_transfer;
        begin
            @(negedge pclk_i);
            drive_idle();
        end
    endtask

    initial begin
        $dumpfile("tb_apb_mux.vcd");
        $dumpvars(0, tb_apb_mux);

        errors    = 0;
        pclk_i    = 1'b0;
        presetn_i = 1'b0;
        drive_idle();
        prdata_i  = {
            32'h4444_4444,
            32'h3333_3333,
            32'h2222_2222,
            32'h1111_1111
        };
        pready_i  = {SLAVE_NUM{1'b1}};
        pslverr_i = {SLAVE_NUM{1'b0}};

        repeat (2) @(posedge pclk_i);
        presetn_i = 1'b1;
        @(posedge pclk_i);
        #1;
        check(psel_o == 4'b0000, "reset leaves slave selects idle");
        check(master_pready_o == 1'b1, "reset releases master ready");
        check(master_pslverr_o == 1'b0, "reset clears master error");

        start_setup(32'h0000_1004, 1'b1, 32'hA5A5_5A5A, 4'b1111, 3'b101);
        @(posedge pclk_i);
        #1;
        check(psel_o == 4'b0010, "registered write setup selects slave 1");
        check(penable_o == 4'b0000, "registered setup phase keeps PENABLE low");
        check(master_pready_o == 1'b0, "master waits while downstream setup is issued");
        check(pwrite_o[1] == 1'b1, "write signal registered");
        check(pwdata_o[1*DATA_WIDTH +: DATA_WIDTH] == 32'hA5A5_5A5A, "write data registered");
        check(pstrb_o[1*STRB_WIDTH +: STRB_WIDTH] == 4'b1111, "write strobe registered");
        check(pprot_o[1*3 +: 3] == 3'b101, "protection bits registered");

        start_access();
        @(posedge pclk_i);
        #1;
        check(penable_o == 4'b0010, "registered access phase enables selected slave");
        check(master_pready_o == 1'b0, "master still waits during downstream access");

        @(posedge pclk_i);
        #1;
        check(master_pready_o == 1'b1, "write response is registered back to master");
        check(master_pslverr_o == 1'b0, "write response has no error");
        end_transfer();

        start_setup(32'h0000_2008, 1'b0, 32'h0000_0000, 4'b0000, 3'b000);
        @(posedge pclk_i);
        #1;
        check(psel_o == 4'b0100, "registered read setup selects slave 2");

        start_access();
        @(posedge pclk_i);
        #1;
        check(penable_o == 4'b0100, "registered read access enables slave 2");

        @(posedge pclk_i);
        #1;
        check(master_prdata_o == 32'h3333_3333, "read data returned from slave 2");
        check(master_pready_o == 1'b1, "ready returned from slave 2");
        check(master_pslverr_o == 1'b0, "error returned from slave 2");
        end_transfer();

        pready_i[2] = 1'b0;
        start_setup(32'h0000_200C, 1'b0, 32'h0000_0000, 4'b0000, 3'b000);
        @(posedge pclk_i);
        start_access();
        @(posedge pclk_i);
        @(posedge pclk_i);
        #1;
        check(master_pready_o == 1'b0, "wait state is held while selected slave is not ready");

        @(negedge pclk_i);
        pready_i[2] = 1'b1;
        @(posedge pclk_i);
        #1;
        check(master_pready_o == 1'b1, "wait state completes after selected slave is ready");
        end_transfer();

        pslverr_i[2] = 1'b1;
        start_setup(32'h0000_2010, 1'b0, 32'h0000_0000, 4'b0000, 3'b000);
        @(posedge pclk_i);
        start_access();
        @(posedge pclk_i);
        @(posedge pclk_i);
        #1;
        check(master_pslverr_o == 1'b1, "error returned from selected slave");
        pslverr_i[2] = 1'b0;
        end_transfer();

        start_setup(32'h0000_8000, 1'b0, 32'h0000_0000, 4'b0000, 3'b000);
        @(posedge pclk_i);
        #1;
        check(psel_o == 4'b0000, "decode miss selects no slave");
        check(master_pready_o == 1'b1, "decode miss completes immediately");
        check(master_pslverr_o == 1'b1, "decode miss reports error");
        check(master_prdata_o == 32'h0000_0000, "decode miss returns zero data");
        end_transfer();

        @(posedge pclk_i);
        if (errors == 0) begin
            $display("PASS: tb_apb_mux");
        end else begin
            $display("FAIL: tb_apb_mux with %0d error(s)", errors);
        end
        $finish;
    end

endmodule
